import CullhawkCore
import SwiftUI

/// Copies photos off one or more cards into a new shoot folder, renamed,
/// then opens it for culling.
struct ImportSheet: View {
    @Environment(CullSession.self) private var session
    @Environment(\.dismiss) private var dismiss
    @AppStorage("importTemplate") private var template = Importer.defaultTemplate
    @AppStorage("importOpensShoot") private var opensShoot = true

    @State private var sources: [URL] = []
    @State private var destination: URL?
    @State private var plan: Importer.Plan?
    @State private var planError: String?
    @State private var isPlanning = false

    private enum Stage: Equatable { case options, copying, done }
    @State private var stage = Stage.options
    @State private var done = 0
    @State private var failures: [String] = []
    @State private var task: Task<Void, Never>?

    var body: some View {
        Group {
            switch stage {
            case .options: options
            case .copying: copying
            case .done: finished
            }
        }
        .frame(width: 560, height: 600)
        .padding(24)
        .background(Theme.sheet)
        .font(.brand(.body))
        .animation(Theme.bouncy, value: stage)
        .interactiveDismissDisabled(stage == .copying)
        .onAppear { if sources.isEmpty { sources = Self.mountedCards() } }
        .task(id: planKey) { await replan() }
    }

    private var planKey: String {
        sources.map(\.path).joined(separator: "|") + "→" + (destination?.path ?? "") + "#" + template
    }

    private var options: some View {
        VStack(spacing: 16) {
            VStack(spacing: 6) {
                Image(systemName: "sdcard")
                    .font(.brand(size: 36))
                    .foregroundStyle(Theme.accent.gradient)
                Text("Import from cards").font(.brand(.title2, .semibold))
                Text("Copies every photo into one shoot folder, numbered in the order they were taken across all cards. Backup copies from a second card slot are copied once.")
                    .multilineTextAlignment(.center)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Form {
                Section {
                    if sources.isEmpty {
                        Text("No cards found. Add a card or folder.").foregroundStyle(.secondary)
                    }
                    ForEach(sources, id: \.self) { source in
                        HStack {
                            Image(systemName: source.path.hasPrefix("/Volumes/") ? "sdcard.fill" : "folder.fill")
                                .foregroundStyle(Theme.accent)
                            Text(source.lastPathComponent)
                            Spacer()
                            Button {
                                sources.removeAll { $0 == source }
                            } label: {
                                Image(systemName: "minus.circle.fill").foregroundStyle(.secondary)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    Button("Add Card or Folder…") { addSources() }
                } header: {
                    Text("From")
                }
                Section {
                    LabeledContent("Folder") {
                        HStack {
                            Text(destination?.lastPathComponent ?? "Not chosen").foregroundStyle(destination == nil ? .secondary : .primary)
                            Button("Choose…") { chooseDestination() }
                        }
                    }
                    TextField("Name", text: $template)
                    Text(Importer.tokens.map { "\($0.token) \($0.meaning)" }.joined(separator: " · "))
                        .font(.brand(.caption))
                        .foregroundStyle(.secondary)
                    Toggle("Start culling when the copy is done", isOn: $opensShoot)
                } header: {
                    Text("To")
                }
                Section {
                    summary
                }
            }
            .formStyle(.grouped)
            .scrollContentBackground(.hidden)
            HStack {
                Button("Cancel", role: .cancel) { dismiss() }
                    .keyboardShortcut(.cancelAction)
                Spacer()
                Button("Import \(plan.map { "\($0.items.count.formatted()) Files" } ?? "")") { start() }
                    .keyboardShortcut(.defaultAction)
                    .buttonStyle(.borderedProminent)
                    .disabled(plan == nil || isPlanning)
            }
        }
    }

    @ViewBuilder
    private var summary: some View {
        if isPlanning {
            HStack { ProgressView().controlSize(.small); Text("Reading cards…").foregroundStyle(.secondary) }
        } else if let planError {
            Text(planError).foregroundStyle(Theme.reject)
        } else if let plan {
            VStack(alignment: .leading, spacing: 4) {
                Text("\(plan.items.count.formatted()) files, \(ByteCountFormatter.string(fromByteCount: plan.totalBytes, countStyle: .file))")
                if !plan.duplicates.isEmpty {
                    Text("\(plan.duplicates.count.formatted()) backup copies skipped").foregroundStyle(.secondary)
                }
                Text(plan.items.prefix(3).map(\.destination.lastPathComponent).joined(separator: ", ") + (plan.items.count > 3 ? "…" : ""))
                    .font(.brand(.caption))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.middle)
            }
        } else {
            Text("Choose where the shoot goes.").foregroundStyle(.secondary)
        }
    }

    private var copying: some View {
        VStack(spacing: 18) {
            ProgressView(value: Double(done), total: Double(max(plan?.items.count ?? 1, 1)))
                .progressViewStyle(.linear)
                .frame(width: 300)
            Text("Copying \(done.formatted()) of \((plan?.items.count ?? 0).formatted())…")
                .monospacedDigit()
                .foregroundStyle(.secondary)
                .contentTransition(.numericText())
            Button("Stop") { task?.cancel() }
        }
        .frame(maxHeight: .infinity)
    }

    private var finished: some View {
        VStack(spacing: 16) {
            Image(systemName: failures.isEmpty ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                .font(.brand(size: 54))
                .foregroundStyle(failures.isEmpty ? Theme.pick : Theme.warning)
                .symbolEffect(.bounce, value: stage)
            Text("\((done - failures.count).formatted()) files copied").font(.brand(.title2, .semibold))
            if !failures.isEmpty {
                Text("\(failures.count) couldn’t be copied")
                    .foregroundStyle(Theme.reject)
                    .help(failures.prefix(10).joined(separator: "\n"))
            }
            Text("Every copy was checked against the original’s size. Keep the cards until you’ve backed the shoot up.")
                .font(.brand(.caption))
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
            HStack {
                if let destination {
                    Button("Show in Finder") { session.revealInFinder(destination) }
                }
                Spacer()
                Button(opensShoot ? "Start Culling" : "Done") {
                    dismiss()
                    if opensShoot, let destination { session.open(destination) }
                }
                .keyboardShortcut(.defaultAction)
                .buttonStyle(.borderedProminent)
            }
            .padding(.top, 8)
        }
        .frame(maxHeight: .infinity)
    }

    private func replan() async {
        // The old plan is for another folder or name, so it can't be imported any more.
        plan = nil
        planError = nil
        guard let destination, !sources.isEmpty else {
            isPlanning = false
            return
        }
        isPlanning = true
        // Let typing in the name field settle before reading every card.
        try? await Task.sleep(for: .milliseconds(300))
        guard !Task.isCancelled else { return }
        let (sources, template) = (sources, template)
        let result = await Task.detached(priority: .userInitiated) {
            Result { try Importer.plan(sources: sources, destination: destination, template: template) }
        }.value
        // Superseded: a newer plan is being read and owns isPlanning now.
        guard !Task.isCancelled else { return }
        isPlanning = false
        switch result {
        case .success(let p):
            plan = p
            planError = nil
        case .failure(let error):
            plan = nil
            planError = String(describing: error)
        }
    }

    private func start() {
        guard let plan else { return }
        done = 0
        failures = []
        stage = .copying
        task = Task {
            let copy = Task.detached(priority: .userInitiated) {
                let failed = Importer.run(plan) { done, _ in
                    // A hop that lands after the copy has finished mustn't undo the final count.
                    Task { @MainActor in if stage == .copying { withAnimation(Theme.snappy) { self.done = done } } }
                }
                // After a stop, count only what actually reached the shoot folder.
                let failedSources = Set(failed.map(\.0))
                let copied = plan.items.filter {
                    !failedSources.contains($0.source) && FileManager.default.fileExists(atPath: $0.destination.path)
                }.count
                return (copied, failed.map { "\($0.0.lastPathComponent): \($0.1)" })
            }
            // Stop has to reach the detached copy, or the whole card is copied anyway.
            let (copied, failed) = await withTaskCancellationHandler { await copy.value } onCancel: { copy.cancel() }
            failures = failed
            done = copied + failed.count
            stage = .done
        }
    }

    private func addSources() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.allowsMultipleSelection = true
        panel.prompt = "Add"
        panel.message = "Choose memory cards or folders to import from"
        guard panel.runModal() == .OK else { return }
        for url in panel.urls where !sources.contains(url) { sources.append(url) }
    }

    private func chooseDestination() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.canCreateDirectories = true
        panel.prompt = "Import Here"
        panel.message = "Choose or create a folder for this shoot"
        if panel.runModal() == .OK { destination = panel.url }
    }

    /// Mounted volumes that look like camera cards: they have a DCIM folder.
    static func mountedCards() -> [URL] {
        let volumes = FileManager.default.mountedVolumeURLs(includingResourceValuesForKeys: nil, options: [.skipHiddenVolumes]) ?? []
        return volumes.filter { FileManager.default.fileExists(atPath: $0.appendingPathComponent("DCIM").path) }
    }
}
