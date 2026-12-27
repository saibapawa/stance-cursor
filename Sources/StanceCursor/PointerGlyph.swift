import AppKit

/// What marks the exact click point: a dot in place of the arrow, or the real cursor image for any
/// other shape (I-beam, link hand, resize arrows...). Add `layer` to a view and call `update`
/// each frame. The overlay draws the dot itself when it can, which is cheaper than moving a
/// layer: it calls `look` each frame, and `update` only when `isDot` is false or the dot is
/// out of its car view's reach.
@MainActor
final class PointerGlyph {
    private struct Shape: Equatable {
        var hotSpot: CGPoint
        var size: CGSize
        var pixels: Data?

        @MainActor
        init(_ cursor: NSCursor) {
            hotSpot = cursor.hotSpot
            size = cursor.image.size
            let image = cursor.image.cgImage(forProposedRect: nil, context: nil, hints: nil)
            pixels = image?.dataProvider?.data as Data?
        }
    }

    private static let dotSize = 9.0

    let layer = CALayer()
    private let arrow = Shape(NSCursor.arrow)
    /// What the layer shows now, to redraw it only on a change.
    private var shown: (shape: Shape?, scale: CGFloat)?

    /// Updates between looks at the system's cursor, which is slow to read (about 2 ms).
    private static let lookInterval = 6
    private var updates = 0
    private var cursor: NSCursor?
    /// The cursor's shape; nil means the dot.
    private var shape: Shape?

    /// True when the pointer is the plain arrow, which the dot stands in for.
    var isDot: Bool { shape == nil }

    /// Reads the system's cursor, on one call in every few.
    func look() {
        if updates % Self.lookInterval == 0 {
            cursor = NSCursor.currentSystem
            shape = cursor.map { Shape($0) }
            if shape == arrow { shape = nil }
        }
        updates += 1
    }

    /// Takes the glyph off the screen until the next `show`.
    func hide() {
        guard !layer.isHidden else { return }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        layer.isHidden = true
        CATransaction.commit()
    }

    /// Looks at the cursor and moves the glyph so that the click point is at `p`, in the
    /// superlayer's y-up coordinates.
    func update(at p: CGPoint, scale: CGFloat) {
        look()
        show(at: p, scale: scale)
    }

    /// Moves the glyph without looking at the cursor again.
    func show(at p: CGPoint, scale: CGFloat) {

        CATransaction.begin()
        CATransaction.setDisableActions(true)
        defer { CATransaction.commit() }

        if layer.isHidden { layer.isHidden = false }
        if shown == nil || shown?.shape != shape || shown?.scale != scale {
            shown = (shape, scale)
            if let cursor, shape != nil {
                showImage(cursor.image, scale: scale)
            } else {
                showDot(scale: scale)
            }
        }

        if let shape {
            // The hot spot is measured from the image's top left.
            layer.position = CGPoint(x: p.x - shape.hotSpot.x, y: p.y + shape.hotSpot.y - shape.size.height)
        } else {
            layer.position = CGPoint(x: p.x - Self.dotSize / 2, y: p.y - Self.dotSize / 2)
        }
    }

    private func showImage(_ image: NSImage, scale: CGFloat) {
        layer.anchorPoint = .zero
        layer.bounds.size = image.size
        layer.cornerRadius = 0
        layer.borderWidth = 0
        layer.backgroundColor = nil
        layer.contentsScale = image.recommendedLayerContentsScale(scale)
        layer.contents = image.layerContents(forContentsScale: layer.contentsScale)
    }

    private func showDot(scale: CGFloat) {
        layer.anchorPoint = .zero
        layer.bounds.size = CGSize(width: Self.dotSize, height: Self.dotSize)
        layer.cornerRadius = Self.dotSize / 2
        // White with a dark rim reads on light and dark backgrounds.
        layer.backgroundColor = .white
        layer.borderColor = .black
        layer.borderWidth = 1
        layer.contentsScale = scale
        layer.contents = nil
    }
}
