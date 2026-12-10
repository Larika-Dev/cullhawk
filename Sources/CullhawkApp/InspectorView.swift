import CullhawkCore
import SwiftUI

/// Everything about the selected photo: the call, the reason, the score and the faces.
struct InspectorView: View {
    @Environment(CullSession.self) private var session

    var body: some View {
        if let photo = session.selectedPhoto {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    preview(photo)
                    decision(photo)
                    ScoreCard(assessment: photo.assessment)
                    if !photo.assessment.issues.isEmpty { issues(photo) }
                    if photo.analysis.faces.contains(where: \.isPrimary) { FacesSection(photo: photo) }
                    DetailsSection(photo: photo)
                }
                .padding(16)
                .animation(Theme.smooth, value: photo.id)
            }
        } else {
            ContentUnavailableView(
                "No Photo Selected",
                systemImage: "photo",
                description: Text("Select a photo to see why Cullhawk scored it the way it did.")
            )
        }
    }

    private func preview(_ photo: CulledPhoto) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            PhotoImage(url: photo.id, size: 1000, placeholderSize: 400)
                .frame(maxWidth: .infinity)
                .aspectRatio(3 / 2, contentMode: .fit)
                .background(Color.black.opacity(0.85))
                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                .onTapGesture(count: 2) { withAnimation(Theme.bouncy) { session.isLoupePresented = true } }
                .help("Double-click to open in the loupe")
            Text(photo.id.lastPathComponent)
                .font(.brand(.headline))
                .lineLimit(1)
                .truncationMode(.middle)
            if let date = photo.analysis.captureDate {
                Text(date.formatted(date: .abbreviated, time: .standard))
                    .font(.brand(.caption))
                    .foregroundStyle(.secondary)
            }
        }
    }

    private func decision(_ photo: CulledPhoto) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            DecisionControl(photo: photo)
            HStack(alignment: .top, spacing: 8) {
                Image(systemName: "text.bubble")
                    .foregroundStyle(Theme.accent)
                Text(photo.reason)
                    .font(.brand(.callout))
                    .fixedSize(horizontal: false, vertical: true)
                    .textSelection(.enabled)
            }
            .padding(10)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Theme.accent.opacity(0.08), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            if session.isOverridden(photo) {
                HStack {
                    Text("Cullhawk suggested \(photo.decision.title.lowercased()).")
                        .foregroundStyle(.secondary)
                    Spacer()
                    Button("Use Suggestion") {
                        session.select(photo.id)
                        session.resetDecision()
                    }
                    .controlSize(.small)
                }
                .font(.brand(.caption))
                .transition(.opacity.combined(with: .move(edge: .top)))
            }
        }
        .animation(Theme.snappy, value: session.isOverridden(photo))
    }

    private func issues(_ photo: CulledPhoto) -> some View {
        Section {
            FlowLayout(spacing: 6) {
                ForEach(photo.assessment.issues, id: \.self) { issue in
                    Chip(text: issue.title, symbol: issue.symbol, color: issue.color)
                        .help(issue.severity == .reject ? "Reject: this alone makes the frame unusable" : "Warning: lowers the score")
                }
            }
        } header: {
            SectionHeader("Issues")
        }
    }
}

private struct SectionHeader: View {
    let title: String
    init(_ title: String) { self.title = title }

    var body: some View {
        Text(title.uppercased())
            .font(.brand(.caption, .semibold))
            .foregroundStyle(.secondary)
            .kerning(0.6)
            .padding(.bottom, 2)
    }
}

/// The overall score as a ring, with each component as a bar.
private struct ScoreCard: View {
    let assessment: Assessment

    var body: some View {
        let b = assessment.breakdown
        let parts: [(String, Double?)] = [
            ("Focus", b.focus), ("Eyes", b.eyes), ("Exposure", b.exposure),
            ("Faces", b.faceQuality), ("Smiles", b.expression), ("Aesthetics", b.aesthetics), ("Composition", b.composition),
        ]
        VStack(alignment: .leading, spacing: 8) {
            SectionHeader("Score")
            HStack(alignment: .center, spacing: 18) {
                ZStack {
                    Circle().stroke(Color.primary.opacity(0.08), lineWidth: 7)
                    Circle()
                        .trim(from: 0, to: assessment.score / 100)
                        .stroke(color(assessment.score / 100), style: StrokeStyle(lineWidth: 7, lineCap: .round))
                        .rotationEffect(.degrees(-90))
                    Text("\(Int(assessment.score.rounded()))")
                        .font(.brand(size: 24, .bold))
                        .monospacedDigit()
                        .contentTransition(.numericText(value: assessment.score))
                }
                .frame(width: 72, height: 72)

                VStack(spacing: 5) {
                    ForEach(parts, id: \.0) { name, value in
                        if let value {
                            HStack(spacing: 8) {
                                Text(name)
                                    .font(.brand(.caption))
                                    .foregroundStyle(.secondary)
                                    .frame(width: 74, alignment: .leading)
                                GeometryReader { proxy in
                                    ZStack(alignment: .leading) {
                                        Capsule().fill(Color.primary.opacity(0.08))
                                        Capsule()
                                            .fill(color(value).gradient)
                                            .frame(width: max(4, proxy.size.width * value))
                                    }
                                }
                                .frame(height: 6)
                            }
                        }
                    }
                }
            }
        }
        .animation(Theme.smooth, value: assessment.score)
    }

    private func color(_ value: Double) -> Color {
        value >= 0.7 ? Theme.pick : value >= 0.45 ? Theme.warning : Theme.reject
    }
}

/// Close-ups of each main face with its eye and focus readings.
private struct FacesSection: View {
    @Environment(CullSession.self) private var session
    let photo: CulledPhoto

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            SectionHeader("Faces")
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 88), spacing: 8)], spacing: 8) {
                let states = photo.assessment.eyeStates
                ForEach(photo.analysis.faces.indices.filter { photo.analysis.faces[$0].isPrimary }, id: \.self) { index in
                    FaceThumb(
                        url: photo.id,
                        face: photo.analysis.faces[index],
                        eyes: states.indices.contains(index) ? states[index] : nil,
                        settings: session.settings
                    )
                }
            }
        }
    }
}

private struct FaceThumb: View {
    let url: URL
    let face: FaceResult
    let eyes: EyeState?
    let settings: CullSettings
    @State private var crop: CGImage?

    var body: some View {
        let sharp = Scoring.sharpnessScore(face.focusSharpness, settings: settings)
        VStack(spacing: 5) {
            ZStack {
                if let crop {
                    Image(decorative: crop, scale: 1).resizable().aspectRatio(contentMode: .fill)
                        .transition(.opacity)
                } else {
                    Rectangle().fill(.quaternary)
                }
            }
            .frame(height: 88)
            .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
            HStack(spacing: 6) {
                indicator("eye", ok: eyes != .closed && eyes != .halfClosed, help: eyes.map {
                    $0 == .closed ? "Eyes closed" : $0 == .halfClosed ? "Eyes half closed" : "Eyes open"
                } ?? "Eyes not found")
                indicator("scope", ok: sharp >= settings.subjectBlurScore,
                          help: String(format: "Focus %.0f%%", sharp * 100))
                if face.isSmiling == true {
                    Image(systemName: "face.smiling")
                        .font(.brand(.caption, .semibold))
                        .foregroundStyle(Theme.accent)
                        .help("Smiling")
                }
                if let quality = face.captureQuality {
                    Text("\(Int(quality * 100))")
                        .font(.brand(.caption2, .semibold))
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                        .help("Vision face quality")
                }
            }
        }
        .task(id: url) {
            guard let image = await ImagePipeline.shared.image(url, size: 1600) else { return }
            let cropped = FacePanel.crop(face.boundingBox, from: image)
            withAnimation(.easeOut(duration: 0.2)) { crop = cropped }
        }
    }

    private func indicator(_ symbol: String, ok: Bool, help: String) -> some View {
        Image(systemName: ok ? symbol : "\(symbol).slash")
            .font(.brand(.caption, .semibold))
            .foregroundStyle(ok ? Theme.pick : Theme.reject)
            .help(help)
    }
}

private struct DetailsSection: View {
    @Environment(CullSession.self) private var session
    let photo: CulledPhoto

    var body: some View {
        let a = photo.analysis
        VStack(alignment: .leading, spacing: 8) {
            SectionHeader("Measurements")
            Grid(alignment: .leading, horizontalSpacing: 12, verticalSpacing: 6) {
                row("Moment", "\(photo.group + 1), frame \(photo.rank) of \(session.momentPhotos(containing: photo.id).count)")
                row("Sharpness", String(format: "%.0f", a.peakSharpness))
                row("Noise", String(format: "σ %.1f", a.noiseSigma))
                row("Motion", String(format: "%.0f%% directional", a.gradientCoherence * 100))
                row("Brightness", a.exposure.meanLuminance.formatted(.percent.precision(.fractionLength(0))))
                row("Clipped", "\(a.exposure.highlightClipping.formatted(.percent.precision(.fractionLength(1)))) highlights")
                if let horizon = a.horizon { row("Horizon", String(format: "%.1f°", horizon.angle)) }
                if let aesthetics = a.aesthetics {
                    row("Aesthetics", String(format: "%+.2f", aesthetics.overall) + (aesthetics.overall >= 0.3 ? ", a standout" : ""))
                }
                if let tone = photo.assessment.tone {
                    row("Exposure fix", String(format: "%+.2f stops", tone.exposure))
                }
                if let framing = photo.assessment.framing {
                    row("Framing", [
                        framing.straightens ? String(format: "straighten %.1f°", framing.angle) : nil,
                        "crop to \(Int((framing.crop.width * 100).rounded()))%",
                    ].compactMap { $0 }.joined(separator: ", "))
                }
                row("Faces", "\(a.faces.filter(\.isPrimary).count) main, \(a.faces.count) total")
            }
            .font(.brand(.caption))
            let people = session.people(in: photo)
            if !people.isEmpty {
                FlowLayout(spacing: 6) {
                    ForEach(people) { person in
                        Button {
                            session.filter = .person(person.id)
                        } label: {
                            HStack(spacing: 5) {
                                PersonAvatar(person: person, diameter: 18)
                                Text(person.title)
                            }
                            .font(.brand(.caption, .medium))
                            .padding(.trailing, 7)
                            .padding(.leading, 2)
                            .padding(.vertical, 2)
                            .background(Color.primary.opacity(0.07), in: Capsule())
                        }
                        .buttonStyle(.plain)
                        .help("Show every frame \(person.title.lowercased()) is in")
                    }
                }
                .padding(.top, 2)
            }
            Button {
                session.revealInFinder(photo.id)
            } label: {
                Label("Show in Finder", systemImage: "folder")
            }
            .controlSize(.small)
            .padding(.top, 4)
        }
    }

    private func row(_ name: String, _ value: String) -> some View {
        GridRow {
            Text(name).foregroundStyle(.secondary)
            Text(value).monospacedDigit().textSelection(.enabled)
        }
    }
}
