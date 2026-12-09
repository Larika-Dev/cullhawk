import Foundation
import ImageIO
import SwiftUI

/// Decodes and caches downscaled photos off the main thread.
final class ImagePipeline: @unchecked Sendable {
    static let shared = ImagePipeline()

    private final class Entry {
        let image: CGImage
        init(_ image: CGImage) { self.image = image }
    }

    // NSCache is thread-safe and evicts under memory pressure.
    private let cache: NSCache<NSString, Entry> = {
        let cache = NSCache<NSString, Entry>()
        cache.totalCostLimit = 768 * 1024 * 1024
        return cache
    }()

    private func key(_ url: URL, _ size: Int) -> NSString { "\(size)|\(url.path)" as NSString }

    func cached(_ url: URL, size: Int) -> CGImage? {
        cache.object(forKey: key(url, size))?.image
    }

    func image(_ url: URL, size: Int) async -> CGImage? {
        if let hit = cached(url, size: size) { return hit }
        let image = await Task.detached(priority: .userInitiated) { Self.decode(url, size: size) }.value
        if let image {
            cache.setObject(Entry(image), forKey: key(url, size), cost: image.bytesPerRow * image.height)
        }
        return image
    }

    /// Prefers the preview a camera embeds in the file (fast for RAW), and
    /// decodes the full image only when that preview is too small.
    private static func decode(_ url: URL, size: Int) -> CGImage? {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
        func thumbnail(always: Bool) -> CGImage? {
            let options: [CFString: Any] = [
                kCGImageSourceCreateThumbnailFromImageAlways: always,
                kCGImageSourceCreateThumbnailFromImageIfAbsent: true,
                kCGImageSourceCreateThumbnailWithTransform: true,
                kCGImageSourceThumbnailMaxPixelSize: size,
            ]
            return CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary)
        }
        if let embedded = thumbnail(always: false), Double(max(embedded.width, embedded.height)) >= Double(size) * 0.75 {
            return embedded
        }
        return thumbnail(always: true)
    }
}

/// A photo that loads asynchronously, showing a smaller cached version
/// while the requested size decodes.
struct PhotoImage: View {
    let url: URL
    var size: Int = 480
    var placeholderSize: Int?
    var contentMode: ContentMode = .fit

    private struct Loaded {
        var url: URL
        var image: CGImage
    }

    @State private var loaded: Loaded?

    /// Only ever shows an image of `url`, even while a reused view is
    /// still loading its new photo.
    private var image: CGImage? {
        if let loaded, loaded.url == url { return loaded.image }
        let pipeline = ImagePipeline.shared
        return pipeline.cached(url, size: size) ?? placeholderSize.flatMap { pipeline.cached(url, size: $0) }
    }

    var body: some View {
        ZStack {
            if let image {
                Image(decorative: image, scale: 1)
                    .resizable()
                    .interpolation(.high)
                    .aspectRatio(contentMode: contentMode)
                    .transition(.opacity)
            } else {
                Rectangle().fill(.quaternary.opacity(0.4))
            }
        }
        .task(id: url) {
            let url = url
            if image == nil, let placeholderSize, let small = await ImagePipeline.shared.image(url, size: placeholderSize) {
                withAnimation(.easeOut(duration: 0.15)) { loaded = Loaded(url: url, image: small) }
            }
            guard let full = await ImagePipeline.shared.image(url, size: size), !Task.isCancelled else { return }
            if loaded?.url == url {
                loaded = Loaded(url: url, image: full)
            } else {
                withAnimation(.easeOut(duration: 0.2)) { loaded = Loaded(url: url, image: full) }
            }
        }
    }
}
