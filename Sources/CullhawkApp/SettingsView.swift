import CullhawkCore
import SwiftUI

/// Plain-language controls over the thresholds. Changes re-cull instantly:
/// nothing needs analysing again.
struct SettingsView: View {
    @Environment(CullSession.self) private var session
    @AppStorage("autoAdvance") private var autoAdvance = true
    @AppStorage("checkForUpdates") private var checkForUpdates = true
    @Environment(Updates.self) private var updates

    var body: some View {
        @Bindable var session = session
        Form {
            Section {
                Picker("Shoot type", selection: Binding(
                    get: { session.settings.shootType },
                    set: { type in
                        var settings = session.settings
                        type.apply(to: &settings)
                        session.settings = settings
                    }
                )) {
                    ForEach(ShootType.allCases) { Text($0.title).tag($0) }
                }
            } header: {
                Text("Shoot")
            } footer: {
                Text(session.settings.shootType.summary).foregroundStyle(.secondary)
            }

            Section {
                strictness("Focus", "How soft a frame can be before it’s rejected", value: focusStrictness)
                strictness("Eyes", "How closed eyes can be before a frame is rejected", value: eyeStrictness)
                strictness("Exposure", "How much clipping and darkness is tolerated", value: exposureStrictness)
            } header: {
                Text("Strictness")
            } footer: {
                Text("Stricter rejects more frames. Changes apply right away.")
                    .foregroundStyle(.secondary)
            }

            Section("Moments") {
                LabeledContent("Grouping") {
                    HStack {
                        Text("Loose").foregroundStyle(.secondary).font(.brand(.caption))
                        Slider(value: grouping, in: 0...1)
                        Text("Tight").foregroundStyle(.secondary).font(.brand(.caption))
                    }
                }
                Stepper(value: $session.settings.maxGapSeconds, in: 5...300, step: 5) {
                    LabeledContent("New moment after", value: "\(Int(session.settings.maxGapSeconds)) s pause")
                }
                Stepper(value: $session.settings.picksPerGroup, in: 1...5) {
                    LabeledContent("Picks per moment", value: "\(session.settings.picksPerGroup)")
                }
                .disabled(session.settings.targetPicks > 0)
                .help(session.settings.targetPicks > 0 ? "Off while culling to a set number of picks" : "")
            }

            Section {
                LabeledContent("Matching") {
                    HStack {
                        Text("Strict").foregroundStyle(.secondary).font(.brand(.caption))
                        Slider(value: $session.settings.personDistance, in: 0.45...0.85)
                        Text("Loose").foregroundStyle(.secondary).font(.brand(.caption))
                    }
                }
            } header: {
                Text("People")
            } footer: {
                Text("How alike two faces from different moments must look to count as one person. Looser joins up more of someone’s photos but may mix up people who look alike.")
                    .foregroundStyle(.secondary)
            }

            Section("Workflow") {
                Toggle("Move to the next photo after marking one", isOn: $autoAdvance)
            }

            Section {
                Toggle("Check for new versions when Cullhawk opens", isOn: $checkForUpdates)
                LabeledContent("Version") {
                    HStack {
                        Text(CullhawkVersion.displayName).foregroundStyle(.secondary)
                        Button("Check Now") { updates.checkNow() }
                            .disabled(updates.isChecking)
                    }
                }
            } header: {
                Text("Updates")
            } footer: {
                Text("Asks GitHub whether a newer release is out, at most once a day. Nothing about you or your photos is sent.")
                    .foregroundStyle(.secondary)
            }

            Section {
                HStack {
                    Spacer()
                    Button("Restore Defaults") {
                        withAnimation { session.settings = CullSettings() }
                    }
                    .disabled(session.settings == CullSettings())
                }
            }
        }
        .formStyle(.grouped)
        .frame(width: 500)
        .fixedSize(horizontal: false, vertical: true)
    }

    private func strictness(_ title: String, _ help: String, value: Binding<Double>) -> some View {
        LabeledContent {
            HStack {
                Text("Relaxed").foregroundStyle(.secondary).font(.brand(.caption))
                Slider(value: value, in: 0...1)
                Text("Strict").foregroundStyle(.secondary).font(.brand(.caption))
            }
        } label: {
            Text(title)
            Text(help)
        }
    }

    /// A 0...1 control that moves several thresholds together, each from its
    /// relaxed value to its strict one (which may be smaller). 0.5 is the
    /// shipped default for each.
    private func scaled(_ keyPaths: [(WritableKeyPath<CullSettings, Double>, from: Double, to: Double)]) -> Binding<Double> {
        Binding {
            let (keyPath, from, to) = keyPaths[0]
            return min(1, max(0, (session.settings[keyPath: keyPath] - from) / (to - from)))
        } set: { t in
            var settings = session.settings
            for (keyPath, from, to) in keyPaths {
                settings[keyPath: keyPath] = from + t * (to - from)
            }
            session.settings = settings
        }
    }

    private var focusStrictness: Binding<Double> {
        scaled([(\.blurRejectScore, 0.1, 0.4), (\.subjectBlurScore, 0.15, 0.45), (\.softWarningScore, 0.3, 0.6)])
    }

    private var eyeStrictness: Binding<Double> {
        scaled([(\.blinkRatio, 0.4, 0.7), (\.halfBlinkRatio, 0.65, 0.85)])
    }

    private var exposureStrictness: Binding<Double> {
        scaled([(\.highlightRejectClipping, 0.4, 0.1), (\.highlightWarningClipping, 0.08, 0.02), (\.shadowRejectClipping, 0.7, 0.3)])
    }

    private var grouping: Binding<Double> {
        scaled([(\.duplicateDistance, 0.85, 0.35)])
    }
}
