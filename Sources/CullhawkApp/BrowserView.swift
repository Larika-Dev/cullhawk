import CullhawkCore
import SwiftUI

struct BrowserView: View {
    @Environment(CullSession.self) private var session
    let thumbnailSize: Double

    var body: some View {
        Group {
            if session.visible.isEmpty {
                ContentUnavailableView {
                    Label("Nothing here", systemImage: "line.3.horizontal.decrease.circle")
                } description: {
                    Text("No photos match this filter.")
                } actions: {
                    Button("Show All Photos") { session.filter = .all }
                }
                .transition(.opacity)
            } else {
                ScrollViewReader { proxy in
                    ScrollView {
                        switch session.layout {
                        case .moments: MomentsList(thumbnailSize: thumbnailSize)
                        case .grid: PhotoGrid(thumbnailSize: thumbnailSize)
                        }
                    }
                    .onChange(of: session.selection) { _, selection in
                        guard let selection else { return }
                        // Keyboard navigation keeps the selection in view, scrolling as little as possible.
                        withAnimation(Theme.smooth) { proxy.scrollTo(selection) }
                    }
                    .onChange(of: session.layout) {
                        guard let selection = session.selection else { return }
                        proxy.scrollTo(selection, anchor: .center)
                    }
                }
            }
        }
        .background(Theme.ink)
    }
}

private struct MomentsList: View {
    @Environment(CullSession.self) private var session
    let thumbnailSize: Double

    var body: some View {
        LazyVStack(alignment: .leading, spacing: 14) {
            ForEach(session.moments) { moment in
                MomentRow(moment: moment, thumbnailSize: thumbnailSize)
            }
        }
        .padding(16)
    }
}

private struct MomentRow: View {
    @Environment(CullSession.self) private var session
    let moment: Moment
    let thumbnailSize: Double

    private var isCurrent: Bool { session.selection.map(moment.photos.contains) ?? false }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text("MOMENT \(moment.id + 1)")
                    .font(.brand(.headline, .bold))
                    .kerning(0.8)
                Text(details)
                    .font(.brand(.subheadline))
                    .foregroundStyle(.secondary)
                Spacer()
            }
            ScrollView(.horizontal) {
                LazyHStack(spacing: 10) {
                    ForEach(moment.photos, id: \.self) { url in
                        if let photo = session.photo(url) {
                            ThumbnailCell(photo: photo, size: thumbnailSize, isBest: photo.rank == 1 && moment.frameCount > 1)
                        }
                    }
                }
                .padding(.vertical, 6)
                .padding(.horizontal, 2)
            }
            .scrollIndicators(.never)
        }
        .padding(14)
        .background {
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(Color.white.opacity(isCurrent ? 0.07 : 0.035))
        }
        .overlay {
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(isCurrent ? Theme.accent.opacity(0.55) : Color.white.opacity(0.05))
        }
        .animation(Theme.snappy, value: isCurrent)
    }

    private var details: String {
        var parts = ["\(moment.frameCount) frame\(moment.frameCount == 1 ? "" : "s")"]
        if moment.photos.count != moment.frameCount { parts.append("\(moment.photos.count) shown") }
        if let date = moment.date { parts.append(date.formatted(date: .omitted, time: .standard)) }
        return parts.joined(separator: " · ")
    }
}

private struct PhotoGrid: View {
    @Environment(CullSession.self) private var session
    let thumbnailSize: Double

    var body: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: thumbnailSize, maximum: thumbnailSize * 1.4), spacing: 12)], spacing: 14) {
            ForEach(session.visible, id: \.self) { url in
                if let photo = session.photo(url) {
                    ThumbnailCell(photo: photo, size: thumbnailSize, isBest: false)
                }
            }
        }
        .padding(16)
    }
}

struct ThumbnailCell: View {
    @Environment(CullSession.self) private var session
    let photo: CulledPhoto
    let size: Double
    /// First of a moment with alternatives: the frame Cullhawk would keep.
    let isBest: Bool

    @State private var isHovering = false

    private var decision: Decision { session.decision(for: photo) }
    private var isSelected: Bool { session.selection == photo.id }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            PhotoImage(url: photo.id, size: size > 220 ? 640 : 400)
                .frame(width: size, height: size * 2 / 3)
                .background(Color.black.opacity(0.85))
                .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                .overlay(alignment: .topLeading) { badge.padding(6) }
                .overlay(alignment: .bottomTrailing) { score.padding(6) }
                .overlay {
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .strokeBorder(isSelected ? Theme.accent : Color.primary.opacity(0.08), lineWidth: isSelected ? 3 : 1)
                }
                .saturation(decision == .reject ? 0.35 : 1)
                .opacity(decision == .reject ? 0.7 : 1)
                .shadow(color: .black.opacity(isHovering || isSelected ? 0.28 : 0.1), radius: isHovering ? 10 : 4, y: isHovering ? 5 : 2)
                .scaleEffect(isHovering && !isSelected ? 1.025 : 1)

            HStack(spacing: 4) {
                Text(photo.id.lastPathComponent)
                    .lineLimit(1)
                    .truncationMode(.middle)
                if let issue = photo.assessment.rejects.first ?? photo.assessment.warnings.first {
                    Spacer(minLength: 2)
                    Image(systemName: issue.symbol)
                        .foregroundStyle(issue.color)
                        .help(issue.title)
                }
            }
            .font(.brand(.caption))
            .foregroundStyle(isSelected ? .primary : .secondary)
            .frame(width: size, alignment: .leading)
        }
        .contentShape(Rectangle())
        .onHover { hovering in withAnimation(Theme.snappy) { isHovering = hovering } }
        .onTapGesture(count: 2) {
            session.select(photo.id)
            withAnimation(Theme.bouncy) { session.isLoupePresented = true }
        }
        .simultaneousGesture(TapGesture().onEnded { session.select(photo.id) })
        .animation(Theme.snappy, value: isSelected)
        .animation(Theme.snappy, value: decision)
        .help(photo.reason)
        .id(photo.id)
        .contextMenu { PhotoContextMenu(photo: photo) }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(photo.id.lastPathComponent), \(decision.title), score \(Int(photo.assessment.score))")
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    private var badge: some View {
        HStack(spacing: 4) {
            if decision != .alternate {
                Image(systemName: decision.symbol)
                    .font(.brand(size: 15, .semibold))
                    .foregroundStyle(.white, decision.color)
                    .symbolEffect(.bounce, value: decision)
                    .transition(.scale.combined(with: .opacity))
            }
            if isBest && decision == .pick {
                Text("BEST")
                    .font(.brand(size: 9, .heavy))
                    .padding(.horizontal, 5)
                    .padding(.vertical, 2)
                    .background(Theme.pick, in: Capsule())
                    .foregroundStyle(.white)
            }
            if session.isOverridden(photo) {
                Image(systemName: "hand.point.up.left.fill")
                    .font(.brand(size: 10))
                    .foregroundStyle(.white)
                    .padding(3)
                    .background(.black.opacity(0.45), in: Circle())
                    .help("Your call, not Cullhawk’s")
            }
        }
        .shadow(color: .black.opacity(0.3), radius: 2)
    }

    private var score: some View {
        Text("\(Int(photo.assessment.score.rounded()))")
            .font(.brand(size: 11, .bold))
            .monospacedDigit()
            .padding(.horizontal, 6)
            .padding(.vertical, 2)
            .background(.ultraThinMaterial, in: Capsule())
            .environment(\.colorScheme, .dark)
            .opacity(isHovering || isSelected ? 1 : 0.85)
    }
}

struct PhotoContextMenu: View {
    @Environment(CullSession.self) private var session
    let photo: CulledPhoto

    var body: some View {
        ForEach([Decision.pick, .alternate, .reject], id: \.self) { decision in
            Button {
                session.select(photo.id)
                session.decide(decision)
            } label: {
                Label("Mark as \(decision.title)", systemImage: decision.symbol)
            }
        }
        if session.isOverridden(photo) {
            Button("Use Cullhawk’s Suggestion (\(photo.decision.title))") {
                session.select(photo.id)
                session.resetDecision()
            }
        }
        Divider()
        Button("Open in Loupe") {
            session.select(photo.id)
            withAnimation(Theme.bouncy) { session.isLoupePresented = true }
        }
        Button("Show in Finder") { session.revealInFinder(photo.id) }
        Button("Open in Default App") {
            if Culler.isOpenablePhoto(photo.id) { NSWorkspace.shared.open(photo.id) }
        }
    }
}
