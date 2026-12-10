import CullhawkCore
import SwiftUI

/// Saves subject masks of the picks as PNGs, for editing in apps that take a mask from a file.
struct MaskSheet: View {
    @Environment(CullSession.self) private var session
    @Environment(\.dismiss) private var dismiss
    @AppStorage("maskKind") private var kind = SubjectMask.Kind.people

    private enum Stage: Equatable { case options, writing, done }
    @State private var stage = Stage.options
    @State private var done = 0
    @State private var total = 0
    @State private var summary = ExportSummary()
    @State private var folder: URL?
    @State private var task: Task<Void, Never>?

    private var picks: Int { session.count(for: .decision(.pick)) }

    var body: some View {
        Group {
            switch stage {
            case .options: options
            case .writing: writing
            case .done: finished
            }
        }
        .frame(width: 460, height: 400)
        .padding(24)
        .background(Theme.sheet)
        .font(.brand(.body))
        .animation(Theme.bouncy, value: stage)
        .interactiveDismissDisabled(stage == .writing)
    }

    private var options: some View {
        VStack(spacing: 18) {
            Image(systemName: "person.and.background.dotted")
                .font(.brand(size: 40))
                .foregroundStyle(Theme.accent.gradient)
            VStack(spacing: 6) {
                Text("Subject masks").font(.brand(.title2, .semibold))
                Text("Save a mask of each pick: white where the subject is, black behind. Use them in Photoshop, Affinity or Capture One. Lightroom can’t load masks from files, so it makes its own.")
                    .multilineTextAlignment(.center)
                    .foregroundStyle(.secondary)
            }
            Form {
                Picker("Mask", selection: $kind) {
                    Text("People, with fine hair edges").tag(SubjectMask.Kind.people)
                    Text("Main subject: people, pets or things").tag(SubjectMask.Kind.subject)
                }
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
            Text("Masking \(done.formatted()) of \(total.formatted())…")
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
            Text("\(summary.masks.formatted()) masks saved").font(.brand(.title2, .semibold))
            if summary.skipped > 0 {
                Text("\(summary.skipped.formatted()) had no \(kind == .people ? "people" : "clear subject") to mask")
                    .foregroundStyle(.secondary)
            }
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
        let kind = kind
        task = Task {
            summary = await session.exportMasks(to: destination, kind: kind) { done, _ in
                withAnimation(Theme.snappy) { self.done = done }
            }
            stage = .done
        }
    }
}
