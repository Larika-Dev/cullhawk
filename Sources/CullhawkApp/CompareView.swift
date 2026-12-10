import CullhawkCore
import SwiftUI

/// Similar frames side by side with zoom kept in step, or every face of the
/// moment frame by frame, so the best one is easy to see.
struct CompareView: View {
    @Environment(CullSession.self) private var session
    @State private var zoom = 1.0
    @State private var anchor = UnitPoint.center
    @GestureState private var pinch = 1.0
    @GestureState private var drag = CGSize.zero

    var body: some View {
        if let selected = session.selectedPhoto {
            let photos = session.comparePhotos
            VStack(spacing: 0) {
                header(selected)
                Group {
                    if session.comparesFaces {
                        FaceCompare(moment: session.momentPhotos(containing: selected.id))
                    } else {
                        frames(photos)
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .transition(.opacity)
            }
            .background(Color(white: 0.07))
            .environment(\.colorScheme, .dark)
            .onExitCommand { close() }
            .animation(Theme.smooth, value: session.comparesFaces)
        }
    }

    private func close() {
        withAnimation(Theme.bouncy) { session.isComparePresented = false }
    }

    private func header(_ photo: CulledPhoto) -> some View {
        @Bindable var session = session
        let count = session.momentPhotos(containing: photo.id).count
        return HStack(spacing: 14) {
            Button(action: close) {
                Image(systemName: "xmark")
                    .font(.system(size: 13, weight: .bold))
                    .frame(width: 28, height: 28)
                    .background(.white.opacity(0.1), in: Circle())
            }
            .buttonStyle(.plain)
            .help("Close (Esc)")
            VStack(alignment: .leading, spacing: 2) {
                Text("Moment \(photo.group + 1)").font(.headline)
                Text(session.comparesFaces
                     ? "Every face in all \(count) frames, best frame first"
                     : "The best \(min(count, 4)) of \(count) frames")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer()
            Picker("Compare", selection: $session.comparesFaces) {
                Label("Frames", systemImage: "rectangle.split.2x1").tag(false)
                Label("Faces", systemImage: "person.2.crop.square.stack").tag(true)
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .frame(width: 180)
            if !session.comparesFaces {
                Toggle(isOn: Binding(
                    get: { session.zoomsToFaces },
                    set: { value in withAnimation(Theme.bouncy) { session.zoomsToFaces = value } }
                )) {
                    Label("Zoom to Faces", systemImage: "person.crop.rectangle")
                }
                .toggleStyle(.button)
                .help("Zoom every frame to its faces (Z)")
                Button {
                    withAnimation(Theme.bouncy) {
                        zoom = 1
                        anchor = .center
                    }
                } label: {
                    Label("Fit", systemImage: "arrow.down.right.and.arrow.up.left")
                }
                .disabled(zoom == 1)
                .help("Show whole frames")
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .background(.black.opacity(0.35))
    }

    private func frames(_ photos: [CulledPhoto]) -> some View {
        GeometryReader { proxy in
            let columns = photos.count <= 2 ? photos.count : 2
            let rows = photos.count <= 2 ? 1 : 2
            let spacing = 10.0
            let tile = CGSize(
                width: (proxy.size.width - spacing * Double(columns + 1)) / Double(max(columns, 1)),
                height: (proxy.size.height - spacing * Double(rows + 1)) / Double(rows)
            )
            Grid(horizontalSpacing: spacing, verticalSpacing: spacing) {
                ForEach(0..<rows, id: \.self) { row in
                    GridRow {
                        ForEach(photos.indices.filter { $0 / columns == row }, id: \.self) { index in
                            CompareTile(photo: photos[index], zoom: zoom * pinch, anchor: shifted(anchor, by: drag, tile: tile))
                                .frame(width: tile.width, height: tile.height)
                        }
                    }
                }
            }
            .padding(spacing)
            .gesture(
                MagnifyGesture()
                    .updating($pinch) { value, state, _ in state = value.magnification }
                    .onEnded { value in withAnimation(Theme.bouncy) { zoom = min(8, max(1, zoom * value.magnification)) } }
                    .simultaneously(with: DragGesture(minimumDistance: 4)
                        .updating($drag) { value, state, _ in state = value.translation }
                        .onEnded { value in anchor = shifted(anchor, by: value.translation, tile: tile) })
            )
        }
    }
}

extension CompareView {
    /// Dragging moves the shared point every frame zooms in on, against the
    /// drag, as if pushing the photos around under a window.
    func shifted(_ point: UnitPoint, by translation: CGSize, tile: CGSize) -> UnitPoint {
        guard zoom > 1, tile.width > 0, tile.height > 0 else { return point }
        let factor = zoom - 1
        return UnitPoint(
            x: min(1, max(0, point.x - translation.width / tile.width / factor)),
            y: min(1, max(0, point.y - translation.height / tile.height / factor))
        )
    }
}

/// One frame in the comparison, with its decision underneath.
private struct CompareTile: View {
    @Environment(CullSession.self) private var session
    let photo: CulledPhoto
    let zoom: Double
    let anchor: UnitPoint

    var body: some View {
        let selected = session.selection == photo.id
        VStack(spacing: 8) {
            GeometryReader { proxy in
                let (scale, point, offset) = target(in: proxy.size)
                PhotoImage(url: photo.id, size: 2000, placeholderSize: 640)
                    .frame(width: proxy.size.width, height: proxy.size.height)
                    .scaleEffect(scale, anchor: point)
                    .offset(offset)
                    .frame(width: proxy.size.width, height: proxy.size.height)
                    .clipped()
            }
            .background(.black)
            .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .strokeBorder(selected ? Theme.accent : .white.opacity(0.08), lineWidth: selected ? 3 : 1)
            }
            .overlay(alignment: .topLeading) {
                if photo.rank == 1 {
                    Text("BEST")
                        .font(.system(size: 9, weight: .heavy))
                        .padding(.horizontal, 5)
                        .padding(.vertical, 2)
                        .background(Theme.pick, in: Capsule())
                        .foregroundStyle(.white)
                        .padding(8)
                }
            }
            .onTapGesture { session.select(photo.id) }

            HStack(spacing: 10) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(photo.id.lastPathComponent).font(.callout.weight(.medium)).lineLimit(1)
                    Text(photo.reason).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                }
                Spacer(minLength: 4)
                Text("\(Int(photo.assessment.score.rounded()))")
                    .font(.system(size: 15, weight: .bold, design: .rounded))
                    .monospacedDigit()
                DecisionControl(photo: photo)
                    .controlSize(.small)
            }
        }
        .animation(Theme.bouncy, value: session.zoomsToFaces)
    }

    /// The shared zoom, or this frame's own faces when zooming to faces.
    private func target(in size: CGSize) -> (Double, UnitPoint, CGSize) {
        guard session.zoomsToFaces else { return (zoom, anchor, .zero) }
        let boxes = photo.analysis.faces.filter(\.isPrimary).map(\.boundingBox)
        guard let first = boxes.first else { return (zoom, anchor, .zero) }
        let union = boxes.dropFirst().reduce(first) { $0.union($1) }
        let padded = union.insetBy(dx: -union.width * 0.6, dy: -union.height * 0.6)
        let scale = min(6, max(1, min(1 / padded.width, 1 / padded.height))) * zoom
        // Face boxes are fractions of the photo, which sits letterboxed in the
        // tile, so zoom about the centre and slide the faces there, as the loupe does.
        let aspect = photo.analysis.pixelWidth.flatMap { w in
            photo.analysis.pixelHeight.map { h in h > 0 ? Double(w) / Double(h) : 1.5 }
        } ?? 1.5
        let fitted = size.width / max(size.height, 1) > aspect
            ? CGSize(width: size.height * aspect, height: size.height)
            : CGSize(width: size.width, height: size.width / aspect)
        let offset = CGSize(width: -(union.midX - 0.5) * fitted.width * scale, height: -(union.midY - 0.5) * fitted.height * scale)
        return (scale, .center, offset)
    }
}

/// One row per person, one column per frame, best frame first: blinks,
/// missed focus and the best expression stand out at a glance.
private struct FaceCompare: View {
    @Environment(CullSession.self) private var session
    let moment: [CulledPhoto]

    var body: some View {
        let tracks = FaceTracker.track(moment.map(\.analysis.faces))
        if tracks.isEmpty {
            ContentUnavailableView("No Faces", systemImage: "person.crop.rectangle",
                                   description: Text("Cullhawk didn’t find any main faces in this moment."))
        } else {
            ScrollView([.horizontal, .vertical]) {
                Grid(alignment: .leading, horizontalSpacing: 8, verticalSpacing: 8) {
                    GridRow {
                        Color.clear.frame(width: 1, height: 1)
                        ForEach(moment) { photo in
                            header(photo)
                        }
                    }
                    ForEach(tracks.indices, id: \.self) { row in
                        GridRow {
                            Text("\(row + 1)")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(.secondary)
                                .frame(width: 18)
                            ForEach(Array(moment.enumerated()), id: \.element.id) { column, photo in
                                cell(photo, face: tracks[row][column])
                            }
                        }
                    }
                }
                .padding(16)
            }
        }
    }

    private func header(_ photo: CulledPhoto) -> some View {
        let decision = session.decision(for: photo)
        return HStack(spacing: 4) {
            Image(systemName: decision.symbol).foregroundStyle(decision == .alternate ? .secondary : decision.color)
            Text(photo.id.deletingPathExtension().lastPathComponent).lineLimit(1)
            Spacer(minLength: 0)
            Text("\(Int(photo.assessment.score.rounded()))").monospacedDigit().foregroundStyle(.secondary)
        }
        .font(.caption)
        .frame(width: 132)
        .padding(.vertical, 3)
        .contentShape(Rectangle())
        .onTapGesture { session.select(photo.id) }
    }

    @ViewBuilder
    private func cell(_ photo: CulledPhoto, face index: Int?) -> some View {
        let selected = session.selection == photo.id
        if let index {
            let face = photo.analysis.faces[index]
            let eyes = photo.assessment.eyeStates.indices.contains(index) ? photo.assessment.eyeStates[index] : nil
            let sharp = Scoring.sharpnessScore(face.focusSharpness, settings: session.settings)
            let eyesOK = eyes != .closed && eyes != .halfClosed
            let focusOK = sharp >= session.settings.subjectBlurScore
            FaceCropImage(url: photo.id, box: face.boundingBox)
                .frame(width: 132, height: 132)
                .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                .overlay(alignment: .bottomLeading) {
                    HStack(spacing: 5) {
                        Image(systemName: eyesOK ? "eye" : "eye.slash").foregroundStyle(eyesOK ? Theme.pick : Theme.reject)
                        Image(systemName: focusOK ? "scope" : "scope").foregroundStyle(focusOK ? Theme.pick : Theme.reject)
                        if face.isSmiling == true { Image(systemName: "face.smiling").foregroundStyle(Theme.accent) }
                    }
                    .font(.caption.weight(.semibold))
                    .padding(.horizontal, 6)
                    .padding(.vertical, 3)
                    .background(.black.opacity(0.6), in: Capsule())
                    .padding(5)
                }
                .overlay {
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .strokeBorder(selected ? Theme.accent : .white.opacity(0.08), lineWidth: selected ? 3 : 1)
                }
                .help("\(eyes == .closed ? "Eyes closed" : eyes == .halfClosed ? "Eyes half closed" : "Eyes open"), focus \(Int(sharp * 100))%")
                .onTapGesture { session.select(photo.id) }
        } else {
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(.white.opacity(0.04))
                .frame(width: 132, height: 132)
                .overlay(Text("not found").font(.caption).foregroundStyle(.tertiary))
                .onTapGesture { session.select(photo.id) }
        }
    }
}
