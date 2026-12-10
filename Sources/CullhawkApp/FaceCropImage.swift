import CullhawkCore
import SwiftUI

/// A close crop of one face, loaded off the main thread.
struct FaceCropImage: View {
    let url: URL
    let box: CGRect
    var size = 1600
    @State private var crop: CGImage?
    @State private var loadedFor: String?

    private var key: String { "\(url.path)|\(box.debugDescription)" }

    var body: some View {
        ZStack {
            if let crop, loadedFor == key {
                Image(decorative: crop, scale: 1)
                    .resizable()
                    .aspectRatio(contentMode: .fill)
                    .transition(.opacity)
            } else {
                Rectangle().fill(.quaternary)
            }
        }
        .task(id: key) {
            let key = key
            guard let image = await ImagePipeline.shared.image(url, size: size), !Task.isCancelled else { return }
            let cropped = FacePanel.crop(box, from: image)
            withAnimation(.easeOut(duration: 0.2)) {
                crop = cropped
                loadedFor = key
            }
        }
    }
}

/// A round face for a person, as used in the sidebar and inspector.
struct PersonAvatar: View {
    @Environment(CullSession.self) private var session
    let person: Person
    var diameter: Double = 22

    var body: some View {
        Group {
            if let portrait = session.portrait(of: person) {
                FaceCropImage(url: portrait.url, box: portrait.box, size: 640)
            } else {
                Image(systemName: "person.crop.circle.fill").resizable().foregroundStyle(.secondary)
            }
        }
        .frame(width: diameter, height: diameter)
        .clipShape(Circle())
        .overlay(Circle().strokeBorder(.white.opacity(0.25), lineWidth: 0.5))
    }
}

extension Person {
    var title: String { "Person \(id + 1)" }
}
