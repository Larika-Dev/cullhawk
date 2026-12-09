import CullhawkCore
import SwiftUI

struct CullView: View {
    @Environment(CullSession.self) private var session
    @AppStorage("thumbnailSize") private var thumbnailSize = 180.0

    var body: some View {
        @Bindable var session = session
        NavigationSplitView {
            SidebarView()
                .navigationSplitViewColumnWidth(min: 200, ideal: 230, max: 300)
        } detail: {
            ZStack {
                BrowserView(thumbnailSize: thumbnailSize)
                if session.isLoupePresented, session.selectedPhoto != nil {
                    LoupeView()
                        .transition(.asymmetric(
                            insertion: .opacity.combined(with: .scale(scale: 0.94)),
                            removal: .opacity.combined(with: .scale(scale: 0.97))
                        ))
                        .zIndex(1)
                }
            }
            .animation(Theme.bouncy, value: session.isLoupePresented)
            .inspector(isPresented: $session.isInspectorPresented) {
                InspectorView()
                    .inspectorColumnWidth(min: 280, ideal: 330, max: 440)
            }
        }
        .navigationTitle(session.folder?.lastPathComponent ?? "Cullhawk")
        .navigationSubtitle(subtitle)
        .toolbar { toolbar }
        .sheet(isPresented: $session.isExportPresented) { ExportSheet() }
        .sheet(isPresented: $session.isSneakPeekPresented) { SneakPeekSheet() }
        .dropDestination(for: URL.self) { urls, _ in
            guard let folder = urls.first(where: \.hasDirectoryPath) else { return false }
            session.open(folder)
            return true
        }
    }

    private var subtitle: String {
        guard let result = session.result else { return "" }
        let picks = session.count(for: .decision(.pick))
        return "\(result.photos.count.formatted()) photos · \(result.groupCount.formatted()) moments · \(picks.formatted()) picks"
    }

    @ToolbarContentBuilder
    private var toolbar: some ToolbarContent {
        @Bindable var session = session
        ToolbarItem(placement: .principal) {
            Picker("Layout", selection: $session.layout.animation(Theme.smooth)) {
                ForEach(BrowserLayout.allCases) { layout in
                    Label(layout.title, systemImage: layout.symbol).tag(layout)
                }
            }
            .pickerStyle(.segmented)
            .labelStyle(.iconOnly)
            .help("Moments groups near-duplicates (⌘1). Grid shows every frame (⌘2).")
        }
        ToolbarItem {
            HStack(spacing: 6) {
                Image(systemName: "photo").imageScale(.small)
                Slider(value: $thumbnailSize, in: 110...340)
                    .frame(width: 110)
                    .controlSize(.small)
                Image(systemName: "photo").imageScale(.large)
            }
            .foregroundStyle(.secondary)
            .help("Thumbnail size")
        }
        ToolbarItem {
            Button {
                session.isExportPresented = true
            } label: {
                Label("Export to Lightroom", systemImage: "square.and.arrow.up")
            }
            .help("Write star ratings and labels for Lightroom (⌘E)")
        }
        ToolbarItem {
            Button {
                withAnimation(Theme.smooth) { session.isInspectorPresented.toggle() }
            } label: {
                Label("Inspector", systemImage: "sidebar.right")
            }
            .help("Show or hide details (⌥⌘I)")
        }
    }
}

struct SidebarView: View {
    @Environment(CullSession.self) private var session

    var body: some View {
        @Bindable var session = session
        let rejectIssues = Issue.allCases.filter { $0.severity == .reject && session.count(for: .issue($0)) > 0 }
        let warningIssues = Issue.allCases.filter { $0.severity == .warning && session.count(for: .issue($0)) > 0 }

        List(selection: Binding<PhotoFilter?>(get: { session.filter }, set: { session.filter = $0 ?? .all })) {
            Section("Shoot") {
                row(.all, "All Photos", "photo.on.rectangle.angled", .primary)
                ForEach([Decision.pick, .alternate, .reject], id: \.self) { decision in
                    row(.decision(decision), decision.pluralTitle, decision.symbol, decision.color)
                }
                if session.standoutCount > 0 {
                    row(.standouts, "Standouts", "sparkles", Theme.accent)
                        .help("Frames Apple’s aesthetics model rates highly")
                }
            }
            if !rejectIssues.isEmpty {
                Section("Why Rejected") {
                    ForEach(rejectIssues, id: \.self) { issue in
                        row(.issue(issue), issue.title, issue.symbol, issue.color)
                    }
                }
            }
            if !warningIssues.isEmpty {
                Section("Warnings") {
                    ForEach(warningIssues, id: \.self) { issue in
                        row(.issue(issue), issue.title, issue.symbol, issue.color)
                    }
                }
            }
        }
        .listStyle(.sidebar)
        .safeAreaInset(edge: .bottom) { ProgressSummary().padding(12) }
    }

    private func row(_ filter: PhotoFilter, _ title: String, _ symbol: String, _ color: Color) -> some View {
        Label {
            Text(title)
        } icon: {
            Image(systemName: symbol).foregroundStyle(color)
        }
        .badge(session.count(for: filter))
        .tag(filter)
    }
}

/// How the shoot splits, as a bar that reshapes as decisions change.
private struct ProgressSummary: View {
    @Environment(CullSession.self) private var session

    var body: some View {
        let total = max(1, session.count)
        VStack(alignment: .leading, spacing: 8) {
            GeometryReader { proxy in
                HStack(spacing: 2) {
                    ForEach([Decision.pick, .alternate, .reject], id: \.self) { decision in
                        let share = Double(session.count(for: .decision(decision))) / Double(total)
                        if share > 0 {
                            RoundedRectangle(cornerRadius: 2)
                                .fill(decision == .alternate ? Color.secondary.opacity(0.4) : decision.color)
                                .frame(width: max(3, (proxy.size.width - 4) * share))
                        }
                    }
                }
            }
            .frame(height: 6)
            .clipShape(Capsule())
            .animation(Theme.smooth, value: session.decisionCounts)

            let picks = session.count(for: .decision(.pick))
            Text("\(picks.formatted()) picks from \(session.count.formatted()) — \(Double(picks) / Double(total), format: .percent.precision(.fractionLength(0))) kept")
                .font(.caption)
                .foregroundStyle(.secondary)
                .contentTransition(.numericText())
        }
    }
}
