import CoreGraphics

/// Taller than any menu bar, including a notched one.
private let menuBarMaxHeight = 44.0

/// Whether the on-screen windows include an open menu, in any app. `screens` are the screen sizes.
public func hasOpenMenu(_ windows: [(layer: Int, bounds: CGRect)], screens: [CGSize]) -> Bool {
    let popUp = Int(CGWindowLevelForKey(.popUpMenuWindow))
    let menuBar = Int(CGWindowLevelForKey(.mainMenuWindow))
    return windows.contains { window in
        if window.layer == popUp { return true }
        // At the menu bar's level, skip the bar itself and screen-sized overlays.
        return window.layer == menuBar && window.bounds.height > menuBarMaxHeight
            && !screens.contains(window.bounds.size)
    }
}
