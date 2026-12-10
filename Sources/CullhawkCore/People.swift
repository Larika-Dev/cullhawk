import Foundation

/// One face in one photo of a `CullResult`.
public struct FaceRef: Sendable, Hashable, Codable {
    /// Index into `CullResult.photos`.
    public var photo: Int
    /// Index into that photo's `faces`.
    public var face: Int

    public init(photo: Int, face: Int) {
        self.photo = photo
        self.face = face
    }
}

/// Someone who turns up across the shoot.
public struct Person: Sendable, Identifiable, Equatable {
    /// Stable for the same analyses and settings: people are numbered by
    /// how often they appear, most first.
    public var id: Int
    public var faces: [FaceRef]
    /// Indices into `CullResult.photos` of every photo they're in.
    public var photos: Set<Int>
    /// Their clearest face, for showing who this is.
    public var portrait: FaceRef
}

/// Finds the people in a shoot, so a photographer can check the couple is in
/// every key moment, or look at all the frames of one guest.
///
/// Vision has no face recognition API, so this compares feature prints of each
/// face with its hair and collar. Within a moment people are followed by where
/// they are in the frame, which is far more reliable, and the moment's prints
/// are averaged before comparing across moments. It groups by appearance only
/// and never judges anyone.
public enum People {
    public static func find(in result: CullResult, settings: CullSettings) -> [Person] {
        // People within each moment, followed by position.
        struct Track {
            var faces: [FaceRef]
            var print: [Float]
            var photos: Set<Int>
        }
        var tracks: [Track] = []
        for group in result.groups {
            let frames = group.ranked.map { result.photos[$0].analysis.faces }
            var claimed = Set<FaceRef>()
            for track in FaceTracker.track(frames) {
                let refs = track.enumerated().compactMap { row, face in
                    face.map { FaceRef(photo: group.ranked[row], face: $0) }
                }
                claimed.formUnion(refs)
                let prints = refs.compactMap { result.photos[$0.photo].analysis.faces[$0.face].featurePrint }
                guard let mean = normalizedMean(prints) else { continue }
                tracks.append(Track(faces: refs, print: mean, photos: Set(refs.map(\.photo))))
            }
            // The tracker only follows people in the moment's busiest frame.
            // Anyone else stands alone here and joins a person by look below.
            for photo in group.ranked {
                for (index, face) in result.photos[photo].analysis.faces.enumerated() where face.isPrimary {
                    let ref = FaceRef(photo: photo, face: index)
                    guard !claimed.contains(ref), let print = face.featurePrint.flatMap({ normalized($0) }) else { continue }
                    tracks.append(Track(faces: [ref], print: print, photos: [photo]))
                }
            }
        }

        // Then the same person across moments, by look. Capture order, so a
        // person's appearance can drift slowly through the day.
        tracks.sort { ($0.faces.map(\.photo).min() ?? 0) < ($1.faces.map(\.photo).min() ?? 0) }
        var people: [Track] = []
        var sums: [[Float]] = []
        for track in tracks {
            let candidates = people.indices
                // Two faces in one photo are two people.
                .filter { people[$0].photos.isDisjoint(with: track.photos) }
                .map { ($0, DuplicateGrouper.distance(people[$0].print, track.print)) }
                .filter { $0.1 < settings.personDistance }
            if let (best, _) = candidates.min(by: { $0.1 < $1.1 }) {
                people[best].faces += track.faces
                people[best].photos.formUnion(track.photos)
                for i in sums[best].indices { sums[best][i] += track.print[i] }
                people[best].print = normalized(sums[best]) ?? people[best].print
            } else {
                people.append(track)
                sums.append(track.print)
            }
        }

        let ordered = people
            .filter { $0.photos.count >= 2 }
            .sorted { $0.photos.count != $1.photos.count ? $0.photos.count > $1.photos.count : ($0.faces.first?.photo ?? 0) < ($1.faces.first?.photo ?? 0) }
        return ordered.enumerated().map { index, person in
            let portrait = person.faces.max { a, b in
                clarity(result, a) < clarity(result, b)
            } ?? person.faces[0]
            return Person(id: index, faces: person.faces, photos: person.photos, portrait: portrait)
        }
    }

    /// How good a face is for recognising someone: big and well captured.
    private static func clarity(_ result: CullResult, _ ref: FaceRef) -> Double {
        let face = result.photos[ref.photo].analysis.faces[ref.face]
        return (face.captureQuality ?? 0.5) * face.boundingBox.height
    }

    static func normalizedMean(_ prints: [[Float]]) -> [Float]? {
        guard let first = prints.first, prints.allSatisfy({ $0.count == first.count }) else { return nil }
        var sum = [Float](repeating: 0, count: first.count)
        for p in prints { for i in p.indices { sum[i] += p[i] } }
        return normalized(sum)
    }

    static func normalized(_ v: [Float]) -> [Float]? {
        let length = v.reduce(0) { $0 + $1 * $1 }.squareRoot()
        guard length > 0 else { return nil }
        return v.map { $0 / length }
    }
}
