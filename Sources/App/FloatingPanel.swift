import AppKit
import SwiftUI

/// A rounded window without a title bar that floats over whatever app is in front, without activating this one.
class FloatingPanel: NSPanel {
    private static let cornerRadius = 14.0

    init(title: String, size: CGSize, content: some View) {
        super.init(
            contentRect: CGRect(origin: .zero, size: size), styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered, defer: false
        )
        self.title = title
        isReleasedWhenClosed = false
        // Panels hide while their app is inactive, which is when this one is needed.
        hidesOnDeactivate = false
        level = .floating
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient]
        isOpaque = false
        backgroundColor = .clear
        hasShadow = true

        // Clear is translucent. The other styles cover this.
        let material = NSVisualEffectView(frame: CGRect(origin: .zero, size: size))
        material.material = .popover
        material.state = .active
        material.maskImage = Self.roundedMask
        let host = FirstClickHostingView(rootView: content.clipShape(.rect(cornerRadius: Self.cornerRadius)))
        host.sizingOptions = []
        host.frame = material.bounds
        host.autoresizingMask = [.width, .height]
        material.addSubview(host)
        contentView = material
    }

    /// Rounds the material, and with it the window's shadow. The middle stretches.
    private static var roundedMask: NSImage {
        let side = 2 * cornerRadius + 1
        let image = NSImage(size: NSSize(width: side, height: side), flipped: false) { rect in
            NSBezierPath(roundedRect: rect, xRadius: cornerRadius, yRadius: cornerRadius).fill()
            return true
        }
        image.capInsets = NSEdgeInsets(
            top: cornerRadius, left: cornerRadius, bottom: cornerRadius, right: cornerRadius
        )
        image.resizingMode = .stretch
        return image
    }
}

/// Reacts to a click while another app is active, instead of using it up to come forward.
private final class FirstClickHostingView<Content: View>: NSHostingView<Content> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}
