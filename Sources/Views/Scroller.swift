import SwiftUI

/// Reads and moves the scroll position. SwiftUI offers this only from macOS 15.
@MainActor
@Observable
final class Scroller {
    /// How far the content is scrolled sideways.
    fileprivate(set) var offset = 0.0
    @ObservationIgnored fileprivate weak var scrollView: NSScrollView?

    func scroll(by distance: Double, along axis: Axis = .horizontal) {
        guard let scrollView, let content = scrollView.documentView else { return }
        let clip = scrollView.contentView
        var origin = clip.bounds.origin
        switch axis {
        case .horizontal:
            origin.x = min(max(origin.x + distance, 0), max(content.frame.width - clip.bounds.width, 0))
        case .vertical:
            origin.y = min(max(origin.y + distance, 0), max(content.frame.height - clip.bounds.height, 0))
        }
        clip.scroll(to: origin)
        scrollView.reflectScrolledClipView(clip)
    }

    /// How far to scroll per frame while something is held at `position` in a view of this length:
    /// nothing in the middle, and faster the further out it is.
    static func edgeStep(at position: Double, length: Double) -> Double {
        let zone = 28.0
        let overshoot = position < zone ? position - zone : max(position - (length - zone), 0)
        return min(max(overshoot / 4, -8), 8)
    }
}

/// Sits inside the scroll view to find it.
struct ScrollerAnchor: NSViewRepresentable {
    let scroller: Scroller

    func makeNSView(context: Context) -> AnchorView { AnchorView(scroller: scroller) }

    func updateNSView(_ view: AnchorView, context: Context) {}

    final class AnchorView: NSView {
        private let scroller: Scroller

        init(scroller: Scroller) {
            self.scroller = scroller
            super.init(frame: .zero)
        }

        @available(*, unavailable)
        required init?(coder: NSCoder) { fatalError("Not used") }

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            NotificationCenter.default.removeObserver(self)
            guard let scrollView = enclosingScrollView else { return }
            scroller.scrollView = scrollView
            scrollView.contentView.postsBoundsChangedNotifications = true
            NotificationCenter.default.addObserver(
                self, selector: #selector(didScroll), name: NSView.boundsDidChangeNotification,
                object: scrollView.contentView
            )
            didScroll()
        }

        @objc private func didScroll() {
            let offset = scroller.scrollView?.contentView.bounds.minX ?? 0
            if scroller.offset != offset { scroller.offset = offset }
        }
    }
}
