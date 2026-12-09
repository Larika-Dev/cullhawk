import SwiftUI

struct AnalyzingView: View {
    @Environment(CullSession.self) private var session

    private var fraction: Double {
        session.progressTotal == 0 ? 0 : Double(session.progressDone) / Double(session.progressTotal)
    }

    var body: some View {
        VStack(spacing: 34) {
            Spacer(minLength: 0)
            ZStack {
                Circle()
                    .stroke(Color.primary.opacity(0.08), lineWidth: 10)
                Circle()
                    .trim(from: 0, to: fraction)
                    .stroke(
                        AngularGradient(colors: [Theme.accent.opacity(0.6), Theme.accent], center: .center),
                        style: StrokeStyle(lineWidth: 10, lineCap: .round)
                    )
                    .rotationEffect(.degrees(-90))
                    .animation(.smooth(duration: 0.4), value: fraction)
                VStack(spacing: 2) {
                    Text(fraction, format: .percent.precision(.fractionLength(0)))
                        .font(.system(size: 40, weight: .semibold, design: .rounded))
                        .monospacedDigit()
                        .contentTransition(.numericText(value: fraction))
                        .animation(Theme.snappy, value: fraction)
                    Text("\(session.progressDone.formatted()) of \(session.progressTotal.formatted())")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                        .monospacedDigit()
                }
            }
            .frame(width: 180, height: 180)

            VStack(spacing: 6) {
                Text("Analysing \(session.folder?.lastPathComponent ?? "shoot")")
                    .font(.title2.weight(.semibold))
                TimelineView(.periodic(from: .now, by: 1)) { context in
                    Text(status(now: context.date))
                        .foregroundStyle(.secondary)
                        .monospacedDigit()
                        .contentTransition(.numericText())
                }
            }

            Mosaic(urls: session.recentlyFinished)
                .frame(maxWidth: 760)

            Button("Cancel", role: .cancel) { session.cancelAnalysis() }
                .keyboardShortcut(.cancelAction)
                .controlSize(.large)
            Spacer(minLength: 0)
        }
        .padding(40)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(.background)
    }

    /// Speed and time left, from photos analysed in this session (not remembered ones).
    private func status(now: Date) -> String {
        let analysed = session.progressDone - session.rememberedCount
        let elapsed = now.timeIntervalSince(session.analysisStarted)
        var parts: [String] = []
        if session.rememberedCount > 0 {
            parts.append("\(session.rememberedCount.formatted()) remembered from last time")
        }
        guard analysed >= 4, elapsed > 1 else {
            parts.append("Checking focus, eyes, exposure and duplicates…")
            return parts.joined(separator: " · ")
        }
        let rate = Double(analysed) / elapsed
        let remaining = Double(session.progressTotal - session.progressDone) / rate
        parts.append("\(Int(rate.rounded())) photos/s")
        parts.append(remaining < 60 ? "less than a minute left" : "about \(Int((remaining / 60).rounded(.up))) min left")
        return parts.joined(separator: " · ")
    }
}

/// Thumbnails of photos as they finish, sliding in.
private struct Mosaic: View {
    let urls: [URL]

    var body: some View {
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 8), spacing: 8) {
            ForEach(urls.prefix(16), id: \.self) { url in
                PhotoImage(url: url, size: 200, contentMode: .fill)
                    .frame(height: 62)
                    .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                    .transition(.scale(scale: 0.6).combined(with: .opacity))
            }
        }
        .frame(height: 140, alignment: .top)
        .animation(Theme.bouncy, value: urls)
        .mask(LinearGradient(colors: [.black, .black, .clear], startPoint: .top, endPoint: .bottom))
    }
}
