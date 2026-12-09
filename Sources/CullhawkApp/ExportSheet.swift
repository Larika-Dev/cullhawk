import CullhawkCore
import SwiftUI

struct ExportSheet: View {
    @Environment(CullSession.self) private var session
    @Environment(\.dismiss) private var dismiss
    @AppStorage("embedXMP") private var embed = false
    @AppStorage("writeFraming") private var framing = false

    private enum Stage: Equatable { case options, writing, done }
    @State private var stage = Stage.options
    @State private var summary = ExportSummary()

    var body: some View {
        VStack(spacing: 0) {
            Group {
                switch stage {
                case .options: options
                case .writing: writing
                case .done: done
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .transition(.asymmetric(insertion: .opacity.combined(with: .scale(scale: 0.96)), removal: .opacity))
        }
        .frame(width: 480, height: 500)
        .animation(Theme.bouncy, value: stage)
        .interactiveDismissDisabled(stage == .writing)
    }

    private var options: some View {
        VStack(spacing: 20) {
            Image(systemName: "square.and.arrow.up.on.square")
                .font(.system(size: 40))
                .foregroundStyle(Theme.accent.gradient)
            VStack(spacing: 6) {
                Text("Hand off to Lightroom").font(.title2.weight(.semibold))
                Text("Ratings and labels are written next to your photos. Lightroom reads them on import.")
                    .multilineTextAlignment(.center)
                    .foregroundStyle(.secondary)
            }
            VStack(spacing: 8) {
                mapping(.pick, stars: "★★★–★★★★★", label: "Green label")
                mapping(.alternate, stars: "★", label: "No label")
                mapping(.reject, stars: "No stars", label: "Red label")
            }
            .padding(12)
            .background(Color.primary.opacity(0.04), in: RoundedRectangle(cornerRadius: 12, style: .continuous))

            VStack(alignment: .leading, spacing: 4) {
                Toggle("Also write into JPEG, HEIC and DNG files", isOn: $embed)
                Text(embed
                     ? "Rewrites the metadata of those files. Pixels aren’t re-compressed."
                     : "RAW files always get .xmp sidecars. Existing sidecars are updated, never replaced.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .contentTransition(.opacity)
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            if session.hasFramingSuggestions {
                VStack(alignment: .leading, spacing: 4) {
                    Toggle("Straighten and crop where Cullhawk suggests", isOn: $framing)
                    Text("Adds a straighten and crop you can adjust in Lightroom. Photos you’ve already cropped are left alone.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }

            HStack {
                Button("Cancel", role: .cancel) { dismiss() }
                    .keyboardShortcut(.cancelAction)
                Spacer()
                Button("Write \(session.count.formatted()) Ratings") {
                    stage = .writing
                    Task {
                        summary = await session.exportToLightroom(embed: embed, framing: framing)
                        stage = .done
                    }
                }
                .keyboardShortcut(.defaultAction)
                .buttonStyle(.borderedProminent)
            }
        }
        .padding(24)
    }

    private func mapping(_ decision: Decision, stars: String, label: String) -> some View {
        HStack {
            Label("\(session.count(for: .decision(decision)).formatted()) \(decision.pluralTitle.lowercased())", systemImage: decision.symbol)
                .foregroundStyle(decision.color)
                .frame(width: 150, alignment: .leading)
            Text(stars).foregroundStyle(decision == .reject ? Color.secondary : Theme.accent)
            Spacer()
            Text(label).foregroundStyle(.secondary)
        }
        .font(.callout)
    }

    private var writing: some View {
        VStack(spacing: 16) {
            ProgressView().controlSize(.large)
            Text("Writing ratings…").foregroundStyle(.secondary)
        }
    }

    private var done: some View {
        VStack(spacing: 18) {
            Image(systemName: summary.failures.isEmpty ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                .font(.system(size: 54))
                .foregroundStyle(summary.failures.isEmpty ? Theme.pick : Theme.warning)
                .symbolEffect(.bounce, value: stage)
            Text(summary.failures.isEmpty ? "Ready for Lightroom" : "Mostly done")
                .font(.title2.weight(.semibold))
            VStack(spacing: 4) {
                if summary.sidecars > 0 { Text("\(summary.sidecars.formatted()) sidecars written") }
                if summary.embedded > 0 { Text("\(summary.embedded.formatted()) files updated") }
                if summary.skipped > 0 { Text("\(summary.skipped.formatted()) JPEG/HEIC files skipped (embedding is off)") }
                if !summary.failures.isEmpty {
                    Text("\(summary.failures.count) couldn’t be written").foregroundStyle(Theme.reject)
                        .help(summary.failures.prefix(10).joined(separator: "\n"))
                }
            }
            .foregroundStyle(.secondary)
            Text("Already imported? In Lightroom, select the photos and choose Metadata › Read Metadata from Files.")
                .font(.caption)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 20)
            HStack {
                if let folder = session.folder {
                    Button("Show in Finder") { session.revealInFinder(folder) }
                }
                Spacer()
                Button("Done") { dismiss() }
                    .keyboardShortcut(.defaultAction)
                    .buttonStyle(.borderedProminent)
            }
        }
        .padding(24)
    }
}
