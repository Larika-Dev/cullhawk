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
                    .font(.brand(size: 13, .bold))
                    .frame(width: 28, height: 28)
                    .background(.white.opacity(0.1), in: Circle())
            }
            .buttonStyle(.plain)
            .help("Close (Space or Esc)")

            VStack(alignment: .leading, spacing: 2) {
                Text(photo.id.lastPathComponent).font(.brand(.headline))
                Text("Moment \(photo.group + 1) · #\(photo.rank) of \(moment.count) · score \(Int(photo.assessment.score.rounded()))")
                    .font(.brand(.caption))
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
                .font(.brand(.callout))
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
                                        .font(.brand(size: 11, .bold))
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

/// The photo fitted to the space, zoomable by pinch, scroll, double-click or
/// face zoom. Zooming is AppKit's own scroll-view magnification, so it follows
/// the pointer and the fingers exactly, the way Preview does.
private struct ZoomableImage: View {
    @Environment(CullSession.self) private var session
    let photo: CulledPhoto

    @State private var aspect: Double?
    @State private var zoom = ZoomController()

    var body: some View {
        GeometryReader { proxy in
            let fitted = fittedSize(in: proxy.size)
            MagnifyingScrollView(controller: zoom, contentSize: fitted) {
                content(fitted: fitted)
            }
            .onChange(of: fitted) { applyFaceZoom(fitted: fitted, animated: false) }
            .onChange(of: session.zoomsToFaces) { applyFaceZoom(fitted: fitted, animated: true) }
            .onChange(of: photo.id) {
                zoom.reset(animated: false)
                applyFaceZoom(fitted: fitted, animated: false)
            }
        }
        .task(id: photo.id) {
            if let image = await ImagePipeline.shared.image(photo.id, size: 640) {
                aspect = Double(image.width) / Double(image.height)
            }
        }
    }

    /// What's inside the scroll view. It lives in its own AppKit host, so it
    /// gets what it needs passed in rather than from the environment.
    private func content(fitted: CGSize) -> some View {
        let scale = zoom.magnification
        return ZStack(alignment: .topLeading) {
            PhotoImage(url: photo.id, size: 2800, placeholderSize: 640)
                .frame(width: fitted.width, height: fitted.height)
            if session.showsCropGuide, let framing = photo.assessment.framing {
                CropGuide(framing: framing, fitted: fitted, scale: scale)
            }
            if session.showsFaceBoxes {
                ForEach(Array(photo.analysis.faces.enumerated()), id: \.offset) { index, face in
                    FaceBox(
                        face: face,
                        eyes: photo.assessment.eyeStates.indices.contains(index) ? photo.assessment.eyeStates[index] : nil,
                        settings: session.settings, fitted: fitted, scale: scale
                    )
                }
            }
        }
        .frame(width: fitted.width, height: fitted.height, alignment: .topLeading)
        .contentShape(Rectangle())
        .gesture(SpatialTapGesture(count: 2).onEnded { tap in
            if zoom.magnification > 1.05 {
                session.zoomsToFaces = false
                zoom.reset(animated: true)
            } else {
                zoom.zoom(to: 2.5, at: tap.location, animated: true)
            }
        })
        .gesture(DragGesture(minimumDistance: 2, coordinateSpace: .global)
            .onChanged { zoom.drag(to: $0.translation) }
            .onEnded { _ in zoom.endDrag() })
        .environment(\.colorScheme, .dark)
        .font(.brand(.body))
    }

    private func applyFaceZoom(fitted: CGSize, animated: Bool) {
        guard session.zoomsToFaces, let target = faceTarget else {
            if !session.zoomsToFaces { zoom.reset(animated: animated) }
            return
        }
        let rect = CGRect(
            x: target.minX * fitted.width, y: target.minY * fitted.height,
            width: target.width * fitted.width, height: target.height * fitted.height
        )
        zoom.zoom(toFit: rect, animated: animated)
    }

    private func fittedSize(in size: CGSize) -> CGSize {
        let a = aspect ?? 1.5
        let room = CGSize(width: max(1, size.width - 36), height: max(1, size.height - 36))
        return room.width / room.height > a
            ? CGSize(width: room.height * a, height: room.height)
            : CGSize(width: room.width, height: room.width / a)
    }

    /// All main faces with room around them, as a fraction of the frame.
    private var faceTarget: CGRect? {
        let boxes = photo.analysis.faces.filter(\.isPrimary).map(\.boundingBox)
        guard let first = boxes.first else { return nil }
        let union = boxes.dropFirst().reduce(first) { $0.union($1) }
        let padded = union.insetBy(dx: -union.width * 0.6, dy: -union.height * 0.6)
        return padded.intersection(CGRect(x: 0, y: 0, width: 1, height: 1))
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
                .font(.brand(size: 11, .semibold))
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
                    .font(.brand(size: 10, .semibold))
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
                        .font(.brand(.callout, .medium))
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
