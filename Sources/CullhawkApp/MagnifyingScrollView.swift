import AppKit
import Observation
import SwiftUI

/// Drives a `MagnifyingScrollView`: zooms, pans and reports the current zoom.
@MainActor @Observable
final class ZoomController {
    static let range: ClosedRange<Double> = 1...8

    /// 1 shows the whole photo.
    private(set) var magnification = 1.0

    @ObservationIgnored fileprivate weak var scrollView: NSScrollView?
    @ObservationIgnored private var dragOrigin: NSPoint?

    fileprivate func magnificationChanged() {
        let value = scrollView?.magnification ?? 1
        if abs(value - magnification) > 0.001 { magnification = value }
    }

    func reset(animated: Bool) {
        guard let scrollView, let document = scrollView.documentView else { return }
        set(1, centeredAt: NSPoint(x: document.bounds.midX, y: document.bounds.midY), animated: animated)
    }

    /// Zooms to `scale`, keeping `point` (in the photo's own points) under the same spot.
    func zoom(to scale: Double, at point: CGPoint, animated: Bool) {
        set(scale, centeredAt: point, animated: animated)
    }

    /// Zooms so `rect` (in the photo's own points) fills the view.
    func zoom(toFit rect: CGRect, animated: Bool) {
        guard let scrollView, rect.width > 0, rect.height > 0 else { return }
        let visible = scrollView.contentView.frame.size
        let scale = min(visible.width / rect.width, visible.height / rect.height)
        set(scale, centeredAt: NSPoint(x: rect.midX, y: rect.midY), animated: animated)
    }

    /// Pans with a mouse drag, as if pushing the photo around under the view.
    func drag(to translation: CGSize) {
        guard let scrollView, scrollView.magnification > 1.001 else { return }
        let clip = scrollView.contentView
        if dragOrigin == nil { dragOrigin = clip.bounds.origin }
        guard let start = dragOrigin else { return }
        let m = scrollView.magnification
        let target = NSPoint(x: start.x - translation.width / m, y: start.y - translation.height / m)
        clip.scroll(to: clip.constrainBoundsRect(NSRect(origin: target, size: clip.bounds.size)).origin)
        scrollView.reflectScrolledClipView(clip)
    }

    func endDrag() { dragOrigin = nil }

    private func set(_ scale: Double, centeredAt point: NSPoint, animated: Bool) {
        guard let scrollView else { return }
        let clamped = min(Self.range.upperBound, max(Self.range.lowerBound, scale))
        if animated {
            NSAnimationContext.runAnimationGroup { context in
                context.duration = 0.25
                context.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
                scrollView.animator().setMagnification(clamped, centeredAt: point)
            } completionHandler: {
                MainActor.assumeIsolated { self.magnificationChanged() }
            }
        } else {
            scrollView.setMagnification(clamped, centeredAt: point)
            magnificationChanged()
        }
    }
}

/// A SwiftUI view in an AppKit scroll view that zooms like Preview: pinch
/// or ⌘-scroll to zoom where the pointer is, scroll to pan, no overshoot.
/// The content is centred while it's smaller than the view.
struct MagnifyingScrollView<Content: View>: NSViewRepresentable {
    let controller: ZoomController
    let contentSize: CGSize
    @ViewBuilder let content: () -> Content

    func makeNSView(context: Context) -> NSScrollView {
        let scrollView = NSScrollView()
        scrollView.contentView = CenteringClipView()
        scrollView.drawsBackground = false
        scrollView.hasHorizontalScroller = true
        scrollView.hasVerticalScroller = true
        scrollView.autohidesScrollers = true
        scrollView.scrollerStyle = .overlay
        scrollView.allowsMagnification = true
        scrollView.minMagnification = ZoomController.range.lowerBound
        scrollView.maxMagnification = ZoomController.range.upperBound
        scrollView.horizontalScrollElasticity = .none
        scrollView.verticalScrollElasticity = .none

        let host = NSHostingView(rootView: content())
        host.sizingOptions = []
        host.frame = NSRect(origin: .zero, size: contentSize)
        scrollView.documentView = host

        controller.scrollView = scrollView
        scrollView.contentView.postsBoundsChangedNotifications = true
        context.coordinator.observe(scrollView, controller: controller)
        return scrollView
    }

    func updateNSView(_ scrollView: NSScrollView, context: Context) {
        controller.scrollView = scrollView
        guard let host = scrollView.documentView as? NSHostingView<Content> else { return }
        host.rootView = content()
        if host.frame.size != contentSize {
            host.setFrameSize(contentSize)
            scrollView.reflectScrolledClipView(scrollView.contentView)
        }
    }

    func makeCoordinator() -> Coordinator { Coordinator() }

    static func dismantleNSView(_ scrollView: NSScrollView, coordinator: Coordinator) {
        coordinator.stop()
    }

    @MainActor
    final class Coordinator {
        private var tokens: [NSObjectProtocol] = []

        func observe(_ scrollView: NSScrollView, controller: ZoomController) {
            let center = NotificationCenter.default
            for name in [NSScrollView.willStartLiveMagnifyNotification, NSScrollView.didEndLiveMagnifyNotification] {
                tokens.append(center.addObserver(forName: name, object: scrollView, queue: .main) { [weak controller] _ in
                    MainActor.assumeIsolated { controller?.magnificationChanged() }
                })
            }
            tokens.append(center.addObserver(forName: NSView.boundsDidChangeNotification, object: scrollView.contentView, queue: .main) { [weak controller] _ in
                MainActor.assumeIsolated { controller?.magnificationChanged() }
            })
        }

        func stop() {
            tokens.forEach(NotificationCenter.default.removeObserver)
            tokens = []
        }
    }
}

/// Keeps the document centred when it's smaller than the visible area,
/// instead of pinned to a corner.
private final class CenteringClipView: NSClipView {
    override func constrainBoundsRect(_ proposedBounds: NSRect) -> NSRect {
        var rect = super.constrainBoundsRect(proposedBounds)
        guard let document = documentView else { return rect }
        if rect.width > document.frame.width { rect.origin.x = (document.frame.width - rect.width) / 2 }
        if rect.height > document.frame.height { rect.origin.y = (document.frame.height - rect.height) / 2 }
        return rect
    }
}
