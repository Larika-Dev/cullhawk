import CullhawkCore
import SwiftUI

/// A large view of the selected photo over the browser, with the rest of its
/// moment in a filmstrip for comparing.
struct LoupeView: View {
    @Environment(CullSession.self) private var session

    var body: some View {
        if let photo = session.selectedPhoto {
            VStack(spacing: 0) {
                header(photo)
                ZoomableImage(photo: photo)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .clipped()
                footer(photo)
            }
            .background(Color(white: 0.07))
            .environment(\.colorScheme, .dark)
            .onExitCommand { close() }
        }
    }

    private func close() {
        withAnimation(Theme.bouncy) {
            session.isLoupePresented = false
            session.zoomsToFaces = false
        }
    }

    private func header(_ photo: CulledPhoto) -> some View {
        let moment = session.momentPhotos(containing: photo.id)
        return HStack(spacing: 14) {
            Button(action: close) {
                Image(systemName: "xmark")
                    .font(.system(size: 13, weight: .bold))
                    .frame(width: 28, height: 28)
                    .background(.white.opacity(0.1), in: Circle())
            }
            .buttonStyle(.plain)
            .help("Close (Space or Esc)")

            VStack(alignment: .leading, spacing: 2) {
                Text(photo.id.lastPathComponent).font(.headline)
                Text("Moment \(photo.group + 1) · #\(photo.rank) of \(moment.count) · score \(Int(photo.assessment.score.rounded()))")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .contentTransition(.numericText())
            }
            Spacer()
            Toggle(isOn: Binding(
                get: { session.zoomsToFaces },
                set: { value in withAnimation(Theme.bouncy) { session.zoomsToFaces = value } }
            )) {
                Label("Faces", systemImage: "person.crop.rectangle")
            }
            .toggleStyle(.button)
            .disabled(!photo.analysis.faces.contains(where: \.isPrimary))
            .help("Zoom to faces (Z)")
            Toggle(isOn: Binding(
                get: { session.showsFaceBoxes },
                set: { value in withAnimation(Theme.snappy) { session.showsFaceBoxes = value } }
            )) {
                Label("Boxes", systemImage: "viewfinder")
            }
            .toggleStyle(.button)
            .help("Show what Cullhawk checked on each face (F)")
            Toggle(isOn: Binding(
                get: { session.showsCropGuide },
                set: { value in withAnimation(Theme.bouncy) { session.showsCropGuide = value } }
            )) {
                Label("Crop", systemImage: "crop.rotate")
            }
            .toggleStyle(.button)
            .disabled(photo.assessment.framing == nil)
            .help("Show the suggested straighten and crop (C)")
            DecisionControl(photo: photo)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .background(.black.opacity(0.35))
    }

    private func footer(_ photo: CulledPhoto) -> some View {
        VStack(spacing: 10) {
            Text(photo.reason)
                .font(.callout)
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .contentTransition(.opacity)
            Filmstrip(photos: session.momentPhotos(containing: photo.id))
        }
        .padding(.vertical, 12)
        .frame(maxWidth: .infinity)
        .background(.black.opacity(0.35))
    }
}

private struct Filmstrip: View {
    @Environment(CullSession.self) private var session
    let photos: [CulledPhoto]

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView(.horizontal) {
                HStack(spacing: 8) {
                    ForEach(photos) { photo in
                        let selected = session.selection == photo.id
                        let decision = session.decision(for: photo)
                        PhotoImage(url: photo.id, size: 400)
                            .frame(width: 96, height: 64)
                            .background(.black)
                            .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                            .overlay(alignment: .topLeading) {
                                if decision != .alternate {
                                    Image(systemName: decision.symbol)
                                        .font(.system(size: 11, weight: .bold))
                                        .foregroundStyle(.white, decision.color)
                                        .padding(3)
                                }
                            }
                            .overlay {
                                RoundedRectangle(cornerRadius: 6, style: .continuous)
                                    .strokeBorder(selected ? Theme.accent : .white.opacity(0.1), lineWidth: selected ? 2.5 : 1)
                            }
                            .opacity(selected ? 1 : 0.65)
                            .scaleEffect(selected ? 1.06 : 1)
                            .onTapGesture { session.select(photo.id) }
                            .id(photo.id)
                    }
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 4)
                .frame(minWidth: 0)
            }
            .scrollIndicators(.never)
            .onChange(of: session.selection) { _, selection in
                if let selection { withAnimation(Theme.smooth) { proxy.scrollTo(selection, anchor: .center) } }
            }
        }
        .frame(height: 76)
    }
}

/// The photo fitted to the space, zoomable by pinch, double-click or face zoom.
private struct ZoomableImage: View {
    @Environment(CullSession.self) private var session
    let photo: CulledPhoto

    @State private var aspect: Double?
    @State private var manualScale: Double = 1
    @State private var pan: CGSize = .zero
    @GestureState private var pinch: Double = 1
    @GestureState private var drag: CGSize = .zero

    var body: some View {
        GeometryReader { proxy in
            let size = proxy.size
            let fitted = fittedSize(in: size)
            let (scale, offset) = transform(fitted: fitted, in: size)

            ZStack(alignment: .topLeading) {
                PhotoImage(url: photo.id, size: 2800, placeholderSize: 640)
                    .frame(width: fitted.width, height: fitted.height)
                if session.showsCropGuide, let framing = photo.assessment.framing {
                    CropGuide(framing: framing, fitted: fitted, scale: scale)
                        .transition(.opacity)
                }
                if session.showsFaceBoxes {
                    ForEach(Array(photo.analysis.faces.enumerated()), id: \.offset) { index, face in
                        FaceBox(
                            face: face,
                            eyes: photo.assessment.eyeStates.indices.contains(index) ? photo.assessment.eyeStates[index] : nil,
                            settings: session.settings, fitted: fitted, scale: scale
                        )
                    }
                    .transition(.opacity)
                }
            }
            .frame(width: fitted.width, height: fitted.height)
            .shadow(color: .black.opacity(0.5), radius: 24)
            .position(x: size.width / 2, y: size.height / 2)
            .scaleEffect(scale)
            .offset(x: offset.width, y: offset.height)
            .gesture(magnify.simultaneously(with: panGesture))
            .onTapGesture(count: 2) {
                withAnimation(Theme.bouncy) {
                    if manualScale != 1 || pan != .zero {
                        manualScale = 1
                        pan = .zero
                    } else {
                        manualScale = 2.5
                    }
                }
            }
        }
        .padding(18)
        .animation(Theme.bouncy, value: session.zoomsToFaces)
        .animation(Theme.smooth, value: photo.id)
        .task(id: photo.id) {
            if let image = await ImagePipeline.shared.image(photo.id, size: 640) {
                aspect = Double(image.width) / Double(image.height)
            }
        }
        .onChange(of: photo.id) {
            manualScale = 1
            pan = .zero
        }
    }

    private func fittedSize(in size: CGSize) -> CGSize {
        let a = aspect ?? 1.5
        return size.width / size.height > a
            ? CGSize(width: size.height * a, height: size.height)
            : CGSize(width: size.width, height: size.width / a)
    }

    /// Scale and offset that bring the zoom target (the faces, or the whole
    /// frame) to the centre, combined with any manual pinch and pan.
    private func transform(fitted: CGSize, in size: CGSize) -> (Double, CGSize) {
        var base = 1.0
        var center = CGPoint(x: 0.5, y: 0.5)
        if session.zoomsToFaces, let target = faceTarget {
            base = min(6, max(1, min(1 / target.width, 1 / target.height)))
            center = CGPoint(x: target.midX, y: target.midY)
        }
        let scale = base * manualScale * pinch
        // The target's centre relative to the view's centre, before scaling.
        let dx = (center.x - 0.5) * fitted.width
        let dy = (center.y - 0.5) * fitted.height
        return (scale, CGSize(width: -dx * scale + pan.width + drag.width, height: -dy * scale + pan.height + drag.height))
    }

    /// All main faces with room around them, as a fraction of the frame.
    private var faceTarget: CGRect? {
        let boxes = photo.analysis.faces.filter(\.isPrimary).map(\.boundingBox)
        guard let first = boxes.first else { return nil }
        let union = boxes.dropFirst().reduce(first) { $0.union($1) }
        let padded = union.insetBy(dx: -union.width * 0.6, dy: -union.height * 0.6)
        return padded.intersection(CGRect(x: 0, y: 0, width: 1, height: 1))
    }

    private var magnify: some Gesture {
        MagnifyGesture()
            .updating($pinch) { value, state, _ in state = value.magnification }
            .onEnded { value in
                withAnimation(Theme.bouncy) {
                    manualScale = min(8, max(1, manualScale * value.magnification))
                    if manualScale == 1 { pan = .zero }
                }
            }
    }

    private var panGesture: some Gesture {
        DragGesture(minimumDistance: 4)
            .updating($drag) { value, state, _ in state = value.translation }
            .onEnded { value in
                pan.width += value.translation.width
                pan.height += value.translation.height
            }
    }
}

/// The suggested crop: everything outside it dimmed, with thirds lines. The
/// box turns the opposite way to the photo, since straightening turns the
/// photo under a level crop.
private struct CropGuide: View {
    let framing: FramingSuggestion
    let fitted: CGSize
    let scale: Double

    var body: some View {
        let crop = framing.crop
        let rect = CGRect(
            x: crop.minX * fitted.width, y: crop.minY * fitted.height,
            width: crop.width * fitted.width, height: crop.height * fitted.height
        )
        let turn = CGAffineTransform(translationX: rect.midX, y: rect.midY)
            .rotated(by: -framing.angle * .pi / 180)
            .translatedBy(x: -rect.midX, y: -rect.midY)
        let box = Path(rect).applying(turn)
        let thirds = Path { p in
            for i in 1...2 {
                let x = rect.minX + rect.width * Double(i) / 3
                let y = rect.minY + rect.height * Double(i) / 3
                p.move(to: CGPoint(x: x, y: rect.minY)); p.addLine(to: CGPoint(x: x, y: rect.maxY))
                p.move(to: CGPoint(x: rect.minX, y: y)); p.addLine(to: CGPoint(x: rect.maxX, y: y))
            }
        }.applying(turn)

        ZStack(alignment: .topLeading) {
            Path { p in
                p.addRect(CGRect(origin: .zero, size: fitted))
                p.addPath(box)
            }
            .fill(.black.opacity(0.55), style: FillStyle(eoFill: true))
            thirds.stroke(.white.opacity(0.35), lineWidth: 1 / scale)
            box.stroke(.white, lineWidth: 1.5 / scale)
            Text(caption)
                .font(.system(size: 11, weight: .semibold))
                .padding(.horizontal, 7)
                .padding(.vertical, 3)
                .background(.black.opacity(0.6), in: Capsule())
                .foregroundStyle(.white)
                .fixedSize()
                .scaleEffect(1 / scale, anchor: .topLeading)
                .offset(x: rect.minX + 6 / scale, y: rect.minY + 6 / scale)
        }
        .frame(width: fitted.width, height: fitted.height, alignment: .topLeading)
        .allowsHitTesting(false)
    }

    private var caption: String {
        var parts: [String] = []
        if framing.straightens { parts.append(String(format: "Straighten %.1f°", framing.angle)) }
        parts.append("crop to \(Int((framing.crop.width * 100).rounded()))%")
        return parts.joined(separator: " · ")
    }
}

/// A face's box with what Cullhawk measured, green when it passes.
private struct FaceBox: View {
    let face: FaceResult
    let eyes: EyeState?
    let settings: CullSettings
    let fitted: CGSize
    let scale: Double

    var body: some View {
        let box = face.boundingBox
        let sharp = Scoring.sharpnessScore(face.focusSharpness, settings: settings)
        let eyesOK = eyes != .closed && eyes != .halfClosed
        let focusOK = sharp >= settings.subjectBlurScore
        let color: Color = !face.isPrimary ? .gray : (eyesOK && focusOK ? Theme.pick : Theme.reject)

        RoundedRectangle(cornerRadius: 4 / scale)
            .strokeBorder(color, style: StrokeStyle(lineWidth: 2 / scale, dash: face.isPrimary ? [] : [5 / scale, 4 / scale]))
            .frame(width: box.width * fitted.width, height: box.height * fitted.height)
            .overlay(alignment: .bottomLeading) {
                if face.isPrimary {
                    HStack(spacing: 6) {
                        Label(eyes.map { $0 == .closed ? "closed" : $0 == .halfClosed ? "half" : "open" } ?? "—", systemImage: "eye")
                        Label(focusOK ? "sharp" : "soft", systemImage: "scope")
                        if face.isSmiling == true {
                            Label("smiling", systemImage: "face.smiling")
                        }
                    }
                    .font(.system(size: 10, weight: .semibold))
                    .padding(.horizontal, 5)
                    .padding(.vertical, 2)
                    .background(color, in: Capsule())
                    .foregroundStyle(.white)
                    .fixedSize()
                    .scaleEffect(1 / scale, anchor: .topLeading)
                    .offset(y: 20 / scale)
                }
            }
            .offset(x: box.minX * fitted.width, y: box.minY * fitted.height)
    }
}

/// Pick / Alternate / Reject, with a highlight that slides between them.
struct DecisionControl: View {
    @Environment(CullSession.self) private var session
    let photo: CulledPhoto
    @Namespace private var namespace

    var body: some View {
        let current = session.decision(for: photo)
        HStack(spacing: 2) {
            ForEach([Decision.pick, .alternate, .reject], id: \.self) { decision in
                Button {
                    session.select(photo.id)
                    session.decide(decision, advance: false)
                } label: {
                    Label(decision.title, systemImage: decision.symbol)
                        .font(.callout.weight(.medium))
                        .labelStyle(.titleAndIcon)
                        .lineLimit(1)
                        .fixedSize()
                        .padding(.horizontal, 10)
                        .padding(.vertical, 5)
                        .foregroundStyle(current == decision ? (decision == .alternate ? Color.primary : .white) : .secondary)
                        .background {
                            if current == decision {
                                Capsule()
                                    .fill(decision == .alternate ? Color.primary.opacity(0.15) : decision.color)
                                    .matchedGeometryEffect(id: "highlight", in: namespace)
                            }
                        }
                        .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .help("\(decision.title) (\(String(decision.key.character).uppercased()))")
            }
        }
        .padding(3)
        .background(Color.primary.opacity(0.06), in: Capsule())
        .animation(Theme.bouncy, value: current)
    }
}
