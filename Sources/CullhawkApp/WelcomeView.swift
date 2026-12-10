import CullhawkCore
import SwiftUI

struct WelcomeView: View {
    @Environment(CullSession.self) private var session
    @State private var isTargeted = false
    @State private var appeared = false

    var body: some View {
        ZStack {
            Glow(isActive: isTargeted)
            VStack(spacing: 30) {
                VStack(spacing: 14) {
                    HawkMark()
                        .frame(width: 116)
                        .scaleEffect(appeared ? 1 : 0.8)
                        .rotationEffect(.degrees(appeared ? 0 : -8))
                    Text("CULLHAWK")
                        .font(.brand(size: 60, .bold))
                        .kerning(4)
                        .padding(.top, 4)
                    Text("Drop a shoot. Get the best frame of every moment.")
                        .font(.brand(.title3))
                        .foregroundStyle(.secondary)
                }
                .opacity(appeared ? 1 : 0)
                .offset(y: appeared ? 0 : 12)

                VStack(spacing: 10) {
                    DropZone(isTargeted: isTargeted) { session.chooseFolder() }
                    Button {
                        session.isImportPresented = true
                    } label: {
                        Label("Import from cards", systemImage: "sdcard")
                            .font(.brand(.callout, .medium))
                            .foregroundStyle(Theme.accent)
                    }
                    .buttonStyle(.plain)
                    .help("Copy and rename photos from memory cards, then cull them (⇧⌘I)")
                }
                .opacity(appeared ? 1 : 0)
                .offset(y: appeared ? 0 : 20)

                if !session.recentFolders.isEmpty {
                    RecentShoots()
                        .opacity(appeared ? 1 : 0)
                        .offset(y: appeared ? 0 : 28)
                }
            }
            .padding(40)
            .frame(maxWidth: 620)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .overlay(alignment: .bottomTrailing) {
            Text(CullhawkVersion.displayName)
                .font(.brand(.caption))
                .foregroundStyle(.tertiary)
                .padding(14)
        }
        .background(Theme.ink)
        .dropDestination(for: URL.self) { urls, _ in
            guard let folder = urls.first(where: \.hasDirectoryPath) ?? urls.first?.deletingLastPathComponent() else { return false }
            session.open(folder)
            return true
        } isTargeted: { targeted in
            withAnimation(Theme.bouncy) { isTargeted = targeted }
        }
        .onAppear {
            withAnimation(.spring(response: 0.7, dampingFraction: 0.75).delay(0.05)) { appeared = true }
        }
    }
}

/// A soft amber light behind the content that breathes, and flares while a folder hovers.
private struct Glow: View {
    let isActive: Bool

    var body: some View {
        PhaseAnimator([false, true]) { bright in
            RadialGradient(
                colors: [Theme.accent.opacity(isActive ? 0.35 : (bright ? 0.16 : 0.09)), .clear],
                center: .center, startRadius: 0, endRadius: isActive ? 560 : 440
            )
        } animation: { _ in .easeInOut(duration: 3.2) }
        .ignoresSafeArea()
        .allowsHitTesting(false)
    }
}

private struct DropZone: View {
    let isTargeted: Bool
    let choose: () -> Void
    @State private var isHovering = false

    var body: some View {
        Button(action: choose) {
            VStack(spacing: 12) {
                Image(systemName: isTargeted ? "arrow.down.circle.fill" : "photo.stack")
                    .font(.brand(size: 34, .medium))
                    .foregroundStyle(isTargeted ? Theme.accent : .secondary)
                    .contentTransition(.symbolEffect(.replace))
                    .symbolEffect(.bounce, value: isTargeted)
                Text(isTargeted ? "RELEASE TO START CULLING" : "DROP A FOLDER OF PHOTOS HERE")
                    .font(.brand(.headline, .bold))
                    .kerning(1.2)
                    .contentTransition(.opacity)
                HStack(spacing: 4) {
                    Text("or")
                    Text("choose a folder…").foregroundStyle(Theme.accent)
                    Text("⌘O").foregroundStyle(.tertiary).font(.brand(.callout))
                }
                .font(.brand(.callout))
                .foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 38)
            .background {
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .fill(isTargeted ? Theme.accent.opacity(0.12) : Color.white.opacity(isHovering ? 0.06 : 0.035))
            }
            .overlay {
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .strokeBorder(
                        isTargeted || isHovering ? Theme.accent : Color.white.opacity(0.22),
                        style: StrokeStyle(lineWidth: isTargeted ? 2.5 : 1.5, dash: isTargeted ? [] : [8, 6])
                    )
            }
            .scaleEffect(isTargeted ? 1.03 : (isHovering ? 1.01 : 1))
            .contentShape(RoundedRectangle(cornerRadius: 20))
        }
        .buttonStyle(.plain)
        .onHover { hovering in withAnimation(Theme.snappy) { isHovering = hovering } }
        .animation(Theme.bouncy, value: isTargeted)
        .accessibilityLabel("Choose a folder of photos to cull")
    }
}

private struct RecentShoots: View {
    @Environment(CullSession.self) private var session

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("RECENT SHOOTS")
                .font(.brand(.subheadline, .bold))
                .kerning(1)
                .foregroundStyle(.secondary)
                .padding(.leading, 10)
            VStack(spacing: 2) {
                ForEach(session.recentFolders.prefix(5), id: \.self) { folder in
                    RecentRow(folder: folder)
                }
            }
        }
    }
}

private struct RecentRow: View {
    @Environment(CullSession.self) private var session
    let folder: URL
    @State private var isHovering = false

    var body: some View {
        Button { session.open(folder) } label: {
            HStack(spacing: 10) {
                Image(systemName: "folder.fill")
                    .foregroundStyle(Theme.accent.gradient)
                VStack(alignment: .leading, spacing: 1) {
                    Text(folder.lastPathComponent).font(.brand(.body, .medium))
                    Text(folder.deletingLastPathComponent().path(percentEncoded: false).replacingOccurrences(of: NSHomeDirectory(), with: "~"))
                        .font(.brand(.caption))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                }
                Spacer()
                Image(systemName: "arrow.right")
                    .foregroundStyle(.secondary)
                    .opacity(isHovering ? 1 : 0)
                    .offset(x: isHovering ? 0 : -6)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 8)
            .background(Color.primary.opacity(isHovering ? 0.06 : 0), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering in withAnimation(Theme.snappy) { isHovering = hovering } }
        .contextMenu {
            Button("Show in Finder") { session.revealInFinder(folder) }
            Button("Remove from Recents") { withAnimation { session.forgetRecent(folder) } }
        }
    }
}
