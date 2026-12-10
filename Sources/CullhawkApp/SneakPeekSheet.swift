import CullhawkCore
import SwiftUI

/// Exports the picks as JPEGs for sharing the same night.
struct SneakPeekSheet: View {
    @Environment(CullSession.self) private var session
    @Environment(\.dismiss) private var dismiss
    @AppStorage("sneakPeekSize") private var size = 2048
    @AppStorage("sneakPeekFraming") private var applyFraming = false
    @AppStorage("sneakPeekKeepLocation") private var keepLocation = false
    @AppStorage("sneakPeekHeadshots") private var headshots = false

    private enum Stage: Equatable { case options, writing, done }
    @State private var stage = Stage.options
    @State private var done = 0
    @State private var total = 0
    @State private var summary = ExportSummary()
    @State private var folder: URL?
    @State private var task: Task<Void, Never>?

    var body: some View {
        Group {
            switch stage {
            case .options: options
            case .writing: writing
            case .done: finished
            }
        }
        .frame(width: 460, height: 420)
        .padding(24)
        .background(Theme.sheet)
        .font(.brand(.body))
        .animation(Theme.bouncy, value: stage)
        .interactiveDismissDisabled(stage == .writing)
    }

    private var picks: Int { session.count(for: .decision(.pick)) }

    private var options: some View {
        VStack(spacing: 18) {
            Image(systemName: "photo.on.rectangle.angled")
                .font(.brand(size: 40))
                .foregroundStyle(Theme.accent.gradient)
            VStack(spacing: 6) {
                Text("Sneak peeks").font(.brand(.title2, .semibold))
                Text("Save JPEGs of your \(picks == 1 ? "pick" : "\(picks.formatted()) picks") to share tonight. They’re straight out of camera, not edits.")
                    .multilineTextAlignment(.center)
                    .foregroundStyle(.secondary)
            }
            Form {
                Picker("Size", selection: $size) {
                    Text("2048 px, for social media").tag(2048)
                    Text("3000 px, for a client gallery").tag(3000)
                    Text("Full size").tag(0)
                }
                if session.hasFramingSuggestions || session.hasHeadshots {
                    Toggle("Straighten and crop where suggested", isOn: $applyFraming)
                    if session.hasHeadshots {
                        Toggle("Use headshot crops where there’s one person", isOn: $headshots)
                            .disabled(!applyFraming)
                    }
                }
                Toggle("Keep GPS location", isOn: $keepLocation)
            }
            .formStyle(.grouped)
            .scrollContentBackground(.hidden)
            .scrollDisabled(true)
            HStack {
                Button("Cancel", role: .cancel) { dismiss() }
                    .keyboardShortcut(.cancelAction)
                Spacer()
                Button("Choose Folder…") { start() }
                    .keyboardShortcut(.defaultAction)
                    .buttonStyle(.borderedProminent)
                    .disabled(picks == 0)
            }
        }
    }

    private var writing: some View {
        VStack(spacing: 18) {
            ProgressView(value: Double(done), total: Double(max(total, 1)))
                .progressViewStyle(.linear)
                .frame(width: 280)
            Text("Saving \(done.formatted()) of \(total.formatted())…")
                .monospacedDigit()
                .foregroundStyle(.secondary)
                .contentTransition(.numericText())
            Button("Stop") { task?.cancel() }
        }
        .frame(maxHeight: .infinity)
    }

    private var finished: some View {
        VStack(spacing: 16) {
            Image(systemName: summary.failures.isEmpty ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                .font(.brand(size: 54))
                .foregroundStyle(summary.failures.isEmpty ? Theme.pick : Theme.warning)
                .symbolEffect(.bounce, value: stage)
            Text("\(summary.jpegs.formatted()) JPEGs saved").font(.brand(.title2, .semibold))
            if !summary.failures.isEmpty {
                Text("\(summary.failures.count) couldn’t be saved")
                    .foregroundStyle(Theme.reject)
                    .help(summary.failures.prefix(10).joined(separator: "\n"))
            }
            HStack {
                if let folder {
                    Button("Show in Finder") { session.revealInFinder(folder) }
                }
                Spacer()
                Button("Done") { dismiss() }
                    .keyboardShortcut(.defaultAction)
                    .buttonStyle(.borderedProminent)
            }
            .padding(.top, 8)
        }
        .frame(maxHeight: .infinity)
    }

    private func start() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.canCreateDirectories = true
        panel.prompt = "Save Here"
        guard panel.runModal() == .OK, let destination = panel.url else { return }
        if let problem = session.exportProblem(destination) {
            let alert = NSAlert()
            alert.messageText = "Choose another folder"
            alert.informativeText = problem
            alert.runModal()
            return
        }
        folder = destination
        total = picks
        done = 0
        stage = .writing
        let options = JPEGExporter.Options(
            maxPixelSize: size == 0 ? nil : size,
            applyFraming: applyFraming,
            stripLocation: !keepLocation,
            headshot: headshots
        )
        task = Task {
            summary = await session.exportSneakPeeks(to: destination, options: options) { done, _ in
                withAnimation(Theme.snappy) { self.done = done }
            }
            stage = .done
        }
    }
}
