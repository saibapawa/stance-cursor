import CoreGraphics
import Testing

@testable import StanceCore

private let popUp = Int(CGWindowLevelForKey(.popUpMenuWindow))
private let mainMenu = Int(CGWindowLevelForKey(.mainMenuWindow))
private let screens = [CGSize(width: 3008, height: 1692)]
private let strip = (layer: mainMenu, bounds: CGRect(x: 0, y: 0, width: 3008, height: 30))

@Test func menuWindowDetected() {
    let menu = CGRect(x: 100, y: 100, width: 200, height: 300)
    #expect(hasOpenMenu([strip, (popUp, menu)], screens: screens))
    #expect(hasOpenMenu([strip, (mainMenu, menu)], screens: screens))
}

@Test func menuBarAloneIsNotAMenu() {
    #expect(!hasOpenMenu([], screens: screens))
    #expect(!hasOpenMenu([strip, (0, CGRect(x: 0, y: 0, width: 800, height: 600))], screens: screens))
}

/// The Screenshot app keeps a screen-sized window at the menu bar's level.
@Test func screenSizedOverlayIsNotAMenu() {
    let overlay = CGRect(x: 0, y: 0, width: 3008, height: 1692)
    #expect(!hasOpenMenu([strip, (mainMenu, overlay)], screens: screens))
}
