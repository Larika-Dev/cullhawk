import CullhawkCore
import SwiftUI

struct CullView: View {
    @Environment(CullSession.self) private var session
    @AppStorage("thumbnailSize") private var thumbnailSize = 180.0

    var body: some View {
        @Bindable var session = session
        // Plain side-by-side panels rather than a split view, whose sidebar and
        // inspector float as separate glass panes over the window.
        HStack(spacing: 0) {
            if session.isSidebarPresented {
                SidebarView()
                    .frame(width: 236)
                    .background(Theme.panel)
                    .transition(.move(edge: .leading).combined(with: .opacity))
                Rectangle().fill(.white.opacity(0.07)).frame(width: 1)
            }
            ZStack {
                BrowserView(thumbnailSize: thumbnailSize)
                if session.isComparePresented, session.selectedPhoto != nil {
                    CompareView()
                        .transition(.opacity.combined(with: .scale(scale: 0.97)))
                        .zIndex(2)
                }
                if session.isLoupePresented, session.selectedPhoto != nil {
                    LoupeView()
                        .transition(.asymmetric(
                            insertion: .opacity.combined(with: .scale(scale: 0.94)),
                            removal: .opacity.combined(with: .scale(scale: 0.97))
                        ))
                        .zIndex(1)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .clipped()
            .animation(Theme.bouncy, value: session.isLoupePresented)
            .animation(Theme.bouncy, value: session.isComparePresented)
            if session.isInspectorPresented {
                Rectangle().fill(.white.opacity(0.07)).frame(width: 1)
                InspectorView()
                    .frame(width: 330)
                    .background(Theme.panel)
                    .transition(.move(edge: .trailing).combined(with: .opacity))
            }
        }
        .background(Theme.ink)
        .animation(Theme.smooth, value: session.isSidebarPresented)
        .animation(Theme.smooth, value: session.isInspectorPresented)
        .navigationTitle(session.folder?.lastPathComponent ?? "Cullhawk")
        .navigationSubtitle(subtitle)
        .toolbar { toolbar }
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
        ToolbarItem(placement: .navigation) {
            Button {
                withAnimation(Theme.smooth) { session.isSidebarPresented.toggle() }
            } label: {
                Label("Sidebar", systemImage: "sidebar.left")
            }
            .help("Show or hide the sidebar (⌃⌘S)")
        }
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
            Menu {
                Picker("Shoot Type", selection: Binding(
                    get: { session.settings.shootType },
                    set: { type in
                        var settings = session.settings
                        type.apply(to: &settings)
                        session.settings = settings
                    }
                )) {
                    ForEach(ShootType.allCases) { type in
                        Text(type.title).tag(type)
                    }
                }
                .pickerStyle(.inline)
            } label: {
                Label(session.settings.shootType.title, systemImage: "camera.aperture")
                    .labelStyle(.titleAndIcon)
            }
            .help(session.settings.shootType.summary)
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
            if !session.people.isEmpty {
                Section("People") {
                    ForEach(session.people.prefix(12)) { person in
                        Label {
                            Text(person.title)
                        } icon: {
                            PersonAvatar(person: person, diameter: 20)
                        }
                        .badge(person.photos.count)
                        .tag(PhotoFilter.person(person.id))
                        .help("Every frame \(person.title.lowercased()) is in")
                    }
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
        .scrollContentBackground(.hidden)
        .safeAreaInset(edge: .bottom) {
            VStack(spacing: 0) {
                Rectangle().fill(.white.opacity(0.07)).frame(height: 1)
                FilterControls().padding(12)
                Rectangle().fill(.white.opacity(0.07)).frame(height: 1)
                ProgressSummary().padding(12)
            }
            .background(Theme.panel)
        }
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
            Text("\(Decision.pick.counted(picks)) from \(session.count.formatted()) — \(Double(picks) / Double(total), format: .percent.precision(.fractionLength(0))) kept")
                .font(.brand(.caption))
                .foregroundStyle(.secondary)
                .contentTransition(.numericText())
        }
    }
}

/// Score and focus thresholds, and how many picks to keep, at the foot of the sidebar.
private struct FilterControls: View {
    @Environment(CullSession.self) private var session

    var body: some View {
        @Bindable var session = session
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("NARROW DOWN")
                    .font(.brand(.caption, .bold))
                    .kerning(0.8)
                    .foregroundStyle(.secondary)
                Spacer()
                if session.hasThresholds {
                    Button("Clear") {
                        session.minimumScore = 0
                        session.minimumFocus = 0
                    }
                    .buttonStyle(.plain)
                    .font(.brand(.caption, .semibold))
                    .foregroundStyle(Theme.accent)
                }
            }
            threshold("Score", value: $session.minimumScore, in: 0...95, step: 5) { "\(Int($0))+" }
            threshold("Focus", value: $session.minimumFocus, in: 0...0.95, step: 0.05) { "\(Int(($0 * 100).rounded()))%+" }
            HStack(spacing: 6) {
                Toggle("Cull to", isOn: Binding(
                    get: { session.settings.targetPicks > 0 },
                    // Start from today's picks: the photo count would make every usable frame a pick.
                    set: { session.settings.targetPicks = $0 ? max(1, session.count(for: .decision(.pick))) : 0 }
                ))
                .toggleStyle(.checkbox)
                TextField("Picks", value: Binding(
                    get: { session.settings.targetPicks },
                    set: { session.settings.targetPicks = max(1, $0) }
                ), format: .number)
                .textFieldStyle(.roundedBorder)
                .frame(width: 60)
                .disabled(session.settings.targetPicks == 0)
                Text("picks").foregroundStyle(.secondary)
            }
            .font(.brand(.callout))
            .help("Takes the best frame of the strongest moments first, then second-best frames, so the whole day stays covered.")
        }
    }

    private func threshold(
        _ title: String, value: Binding<Double>, in range: ClosedRange<Double>, step: Double, label: @escaping (Double) -> String
    ) -> some View {
        HStack(spacing: 8) {
            Text(title)
                .font(.brand(.callout))
                .frame(width: 40, alignment: .leading)
            Slider(value: value, in: range, step: step)
                .controlSize(.small)
            Text(value.wrappedValue == 0 ? "Any" : label(value.wrappedValue))
                .font(.brand(.callout))
                .monospacedDigit()
                .foregroundStyle(value.wrappedValue == 0 ? .secondary : .primary)
                .frame(width: 38, alignment: .trailing)
        }
    }
}
