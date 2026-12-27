import AppKit
import AudioToolbox
import StanceCore

/// Reads the mouse, keyboard and system state once per frame, without any permissions.
@MainActor
final class InputSampler: NSObject {
    private static let events: [CGEventType] = [.leftMouseDown, .rightMouseDown, .otherMouseDown, .keyDown]
    /// Frames between polls of the volume and the window list.
    private static let pollInterval = 6
    private static let menuLooksAfterInput = 12

    /// Read at once, so that `sample()` works before `start()`.
    private var counts = InputSampler.readCounts()
    /// Kept, as asking for the screens on every frame is not free.
    private var screens: [CGRect] = NSScreen.screens.map(\.frame)
    /// Looks left for another app's menu at the fast rate; a menu only opens on a click or a key.
    private var menuLooks = 0
    private var scroll: CGFloat = 0
    private var scrollMonitors: [Any] = []
    private var appLaunching = false
    private var ownMenuOpen = false
    private var menuWindowOpen = false
    private var frame = 0
    private var volume: (device: AudioDeviceID, level: Float32)?
    private var volumeGap = QuietGap(seconds: 0.6)

    func start() {
        stop()
        counts = Self.readCounts()
        volume = Self.readVolume()

        let add: (NSEvent) -> Void = { [weak self] event in
            self?.scroll += abs(event.scrollingDeltaX) + abs(event.scrollingDeltaY)
        }
        // The global monitor sees other apps' scrolling, the local one our own.
        scrollMonitors = [
            NSEvent.addGlobalMonitorForEvents(matching: .scrollWheel, handler: add),
            NSEvent.addLocalMonitorForEvents(matching: .scrollWheel) { add($0); return $0 },
        ].compactMap { $0 }

        NSWorkspace.shared.notificationCenter.addObserver(
            self, selector: #selector(appWillLaunch),
            name: NSWorkspace.willLaunchApplicationNotification, object: nil)
        NotificationCenter.default.addObserver(
            self, selector: #selector(menuDidOpen),
            name: NSMenu.didBeginTrackingNotification, object: nil)
        NotificationCenter.default.addObserver(
            self, selector: #selector(menuDidClose),
            name: NSMenu.didEndTrackingNotification, object: nil)
        NotificationCenter.default.addObserver(
            self, selector: #selector(screensChanged),
            name: NSApplication.didChangeScreenParametersNotification, object: nil)
        screensChanged()
    }

    func stop() {
        scrollMonitors.forEach(NSEvent.removeMonitor)
        scrollMonitors = []
        NSWorkspace.shared.notificationCenter.removeObserver(self)
        NotificationCenter.default.removeObserver(self)
        scroll = 0
        appLaunching = false
        ownMenuOpen = false
        menuWindowOpen = false
    }

    /// What happened since the last call. Call once per frame.
    func sample() -> MouseSample {
        let p = NSEvent.mouseLocation
        let held = NSEvent.pressedMouseButtons

        let now = Self.readCounts()
        let new = zip(counts, now).map(counterDelta)
        counts = now

        var volumeChanged = false
        frame += 1
        // A click can open a menu. So can a key, but people type far more than they open menus
        // by key, and the slow look below finds those within a second.
        if new[0] + new[1] + new[2] > 0 { menuLooks = Self.menuLooksAfterInput }
        if frame % Self.pollInterval == 0 {
            // The window list is the costly read here, so it is read often only while a menu is
            // open or may be opening, and otherwise now and then, in case one was missed.
            if menuWindowOpen || menuLooks > 0 || frame % (Self.pollInterval * 10) == 0 {
                menuWindowOpen = Self.readMenuWindowOpen()
                menuLooks = max(menuLooks - 1, 0)
            }

            let latest = Self.readVolume()
            // Switching to another output is not a volume change.
            if let old = volume, let latest, old.device == latest.device {
                volumeChanged = volumeGap.pulse(
                    changed: abs(latest.level - old.level) > 0.001,
                    at: ProcessInfo.processInfo.systemUptime)
            }
            volume = latest
        }

        defer {
            scroll = 0
            appLaunching = false
        }
        return MouseSample(
            p: p,
            left: held & 1 != 0, right: held & 2 != 0, other: held & ~3 != 0,
            leftDowns: new[0], rightDowns: new[1], otherDowns: new[2],
            scroll: scroll, volumeChanged: volumeChanged, appLaunching: appLaunching,
            typed: new[3] > 0, menuOpen: ownMenuOpen || menuWindowOpen,
            // Not `NSScreen.main`, which asks the window server each time it is read.
            screen: MouseSample.screenFrame(containing: p, among: screens, main: nil)
        )
    }

    @objc private func appWillLaunch() { appLaunching = true }
    @objc private func menuDidOpen() { ownMenuOpen = true }
    @objc private func menuDidClose() { ownMenuOpen = false }
    @objc private func screensChanged() { screens = NSScreen.screens.map(\.frame) }

    private static func readCounts() -> [UInt32] {
        events.map { CGEventSource.counterForEventType(.combinedSessionState, eventType: $0) }
    }

    /// Other apps' menus, seen as windows. Layers and bounds need no Screen Recording permission.
    private static func readMenuWindowOpen() -> Bool {
        let options: CGWindowListOption = [.optionOnScreenOnly, .excludeDesktopElements]
        let list = CGWindowListCopyWindowInfo(options, kCGNullWindowID) as? [[String: Any]] ?? []
        let windows = list.compactMap { info -> (layer: Int, bounds: CGRect)? in
            guard let layer = info[kCGWindowLayer as String] as? Int,
                  let dictionary = info[kCGWindowBounds as String] as? NSDictionary,
                  let bounds = CGRect(dictionaryRepresentation: dictionary)
            else { return nil }
            return (layer, bounds)
        }
        return hasOpenMenu(windows, screens: NSScreen.screens.map(\.frame.size))
    }

    /// The default output device and its volume. Nil for outputs without a volume control.
    private static func readVolume() -> (device: AudioDeviceID, level: Float32)? {
        func read<T>(_ object: AudioObjectID, _ selector: AudioObjectPropertySelector,
                     _ scope: AudioObjectPropertyScope, into value: inout T) -> Bool {
            var address = AudioObjectPropertyAddress(
                mSelector: selector, mScope: scope, mElement: kAudioObjectPropertyElementMain)
            var size = UInt32(MemoryLayout<T>.size)
            return withUnsafeMutablePointer(to: &value) {
                AudioObjectGetPropertyData(object, &address, 0, nil, &size, $0)
            } == noErr
        }
        var device = AudioDeviceID(0)
        var level = Float32(0)
        guard read(AudioObjectID(kAudioObjectSystemObject), kAudioHardwarePropertyDefaultOutputDevice,
                   kAudioObjectPropertyScopeGlobal, into: &device),
              read(device, kAudioHardwareServiceDeviceProperty_VirtualMainVolume,
                   kAudioDevicePropertyScopeOutput, into: &level)
        else { return nil }
        return (device, level)
    }
}
