import CullhawkCore
import SwiftUI

struct ExportSheet: View {
    @Environment(CullSession.self) private var session
    @Environment(\.dismiss) private var dismiss
    @AppStorage("embedXMP") private var embed = false
    @AppStorage("exportTarget") private var target = MetadataWriter.Target.lightroom
    @AppStorage("exportFraming") private var framing = MetadataWriter.FramingChoice.none
    @AppStorage("exportTone") private var tone = false
    @AppStorage("exportStyle") private var styleID = ""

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
        .frame(width: 520, height: 640)
        .background(Theme.sheet)
        .font(.brand(.body))
        .animation(Theme.bouncy, value: stage)
        .interactiveDismissDisabled(stage == .writing)
    }

    private var options: some View {
        VStack(spacing: 20) {
            Image(systemName: "square.and.arrow.up.on.square")
                .font(.brand(size: 40))
                .foregroundStyle(Theme.accent.gradient)
            VStack(spacing: 6) {
                Text("Hand off your cull").font(.brand(.title2, .semibold))
                Text("Ratings and labels are written next to your photos, where your editing app reads them on import.")
                    .multilineTextAlignment(.center)
                    .foregroundStyle(.secondary)
            }
            VStack(spacing: 8) {
                mapping(.pick, stars: "★★★–★★★★★", label: target == .bridge ? "Approved label" : target == .photoMechanic ? "Green, tagged" : "Green label")
                mapping(.alternate, stars: "★", label: "No label")
                mapping(.reject, stars: target == .bridge ? "Rejected" : "No stars", label: target == .bridge ? "No label" : "Red label")
            }
            .padding(12)
            .background(Color.primary.opacity(0.04), in: RoundedRectangle(cornerRadius: 12, style: .continuous))

            Form {
                Picker("For", selection: $target) {
                    ForEach(MetadataWriter.Target.allCases) { Text($0.title).tag($0) }
                }
                Toggle(isOn: $embed) {
                    Text("Also write into JPEG, HEIC and DNG files")
                    Text(embed
                         ? "Rewrites the metadata of those files. Pixels aren’t re-compressed."
                         : "RAW files always get .xmp sidecars. Existing sidecars are updated, never replaced.")
                }
                if session.hasFramingSuggestions || session.hasHeadshots {
                    Picker(selection: $framing) {
                        Text("None").tag(MetadataWriter.FramingChoice.none)
                        Text("Straighten and crop where suggested").tag(MetadataWriter.FramingChoice.suggested)
                        Text("Headshot crops where there’s one person").tag(MetadataWriter.FramingChoice.headshot)
                    } label: {
                        Text("Crop")
                        Text("You can adjust or reset it in Lightroom. Photos you’ve cropped are left alone.")
                    }
                }
                Toggle(isOn: $tone) {
                    Text("Fix exposure and white balance")
                    Text("Evens out exposure across the shoot and turns on auto white balance.")
                }
                Picker(selection: $styleID) {
                    Text("None").tag("")
                    ForEach(Style.all) { Text($0.name).tag($0.id) }
                } label: {
                    Text("Style")
                    Text(Style.named(styleID)?.summary ?? "Edits saved to the files are never replaced.")
                }
            }
            .formStyle(.grouped)
            .scrollContentBackground(.hidden)
            .scrollDisabled(true)
            .disabled(stage != .options)

            HStack {
                Button("Cancel", role: .cancel) { dismiss() }
                    .keyboardShortcut(.cancelAction)
                Spacer()
                Button("Write \(session.count.formatted()) Ratings") {
                    stage = .writing
                    Task {
                        summary = await session.exportRatings(options: MetadataWriter.Options(
                            embed: embed, target: target, framing: framing, tone: tone, style: Style.named(styleID)
                        ))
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
        .font(.brand(.callout))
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
                .font(.brand(size: 54))
                .foregroundStyle(summary.failures.isEmpty ? Theme.pick : Theme.warning)
                .symbolEffect(.bounce, value: stage)
            Text(summary.failures.isEmpty ? "Ready for \(target == .lightroom ? "Lightroom" : target.title)" : "Mostly done")
                .font(.brand(.title2, .semibold))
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
            // Lightroom usually keeps edits in its catalog only, where Cullhawk can't
            // see them, and reading the files back replaces them with what's on disk.
            Text(target != .lightroom
                 ? "Already open? Ask your app to read metadata from the files again to see the new ratings."
                 : tone || !styleID.isEmpty || framing != .none
                 ? "Already imported? Metadata › Read Metadata from Files replaces Lightroom’s own edits with these, so only use it on photos you haven’t edited, or choose Metadata › Save Metadata to Files before exporting so Cullhawk can see your edits and leave them alone."
                 : "Already imported? In Lightroom, select the photos and choose Metadata › Read Metadata from Files.")
                .font(.brand(.caption))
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
