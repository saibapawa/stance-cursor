import CoreGraphics
import Foundation

/// What the mouse and the Mac did during one frame. Points are global screen points, y up.
public struct MouseSample: Sendable {
    /// Where the pointer is.
    public var p: CGPoint
    /// Which buttons are held.
    public var left, right, other: Bool
    /// New presses this frame.
    public var leftDowns, rightDowns, otherDowns: Int
    public var scroll: CGFloat
    public var volumeChanged: Bool
    public var appLaunching: Bool
    public var typed: Bool
    public var menuOpen: Bool
    /// The frame of the screen containing `p`.
    public var screen: CGRect

    public init(
        p: CGPoint, left: Bool = false, right: Bool = false, other: Bool = false,
        leftDowns: Int = 0, rightDowns: Int = 0, otherDowns: Int = 0, scroll: CGFloat = 0,
        volumeChanged: Bool = false, appLaunching: Bool = false, typed: Bool = false,
        menuOpen: Bool = false, screen: CGRect
    ) {
        self.p = p
        self.left = left
        self.right = right
        self.other = other
        self.leftDowns = leftDowns
        self.rightDowns = rightDowns
        self.otherDowns = otherDowns
        self.scroll = scroll
        self.volumeChanged = volumeChanged
        self.appLaunching = appLaunching
        self.typed = typed
        self.menuOpen = menuOpen
        self.screen = screen
    }
}

extension MouseSample {
    /// The `screen` for a pointer at `p`: the frame containing it, else the nearest one, else
    /// `main`. Never empty.
    public static func screenFrame(containing p: CGPoint, among frames: [CGRect], main: CGRect?) -> CGRect {
        func gap(_ r: CGRect) -> Double {
            hypot(p.x - min(max(p.x, r.minX), r.maxX), p.y - min(max(p.y, r.minY), r.maxY))
        }
        let real = frames.filter { !$0.isEmpty }
        return real.first { $0.contains(p) }
            ?? real.min { gap($0) < gap($1) }
            ?? main.flatMap { $0.isEmpty ? nil : $0 }
            ?? CGRect(x: 0, y: 0, width: 1440, height: 900)
    }
}
