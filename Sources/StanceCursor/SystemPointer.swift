import CoreGraphics
import Foundation
import os
import StanceCore

/// Hides and restores the system pointer.
///
/// macOS also restores it by itself when the process dies, including on a crash or `kill -9`.
/// While the app lives, two things off the main thread make sure a stuck main thread cannot keep
/// the arrow hidden: the quit signals are handled on their own queue, and a watchdog shows the
/// arrow if the main thread stops checking in.
enum SystemPointer {
    private struct State {
        /// The car is on, so the arrow should be hidden.
        var wanted = false
        /// How many hides we hold; each needs its own show.
        var hides = 0
        /// The app is quitting; nothing may hide the arrow any more.
        var quitting = false
        var watch = HangWatch(limit: SystemPointer.hangLimit, now: SystemPointer.now())
    }

    /// Taken on the main thread, the signal queue and the watchdog's queue. The CG cursor calls
    /// made under it are safe on any thread.
    private static let state = OSAllocatedUnfairLock(initialState: State())
    private nonisolated(unsafe) static var signalSources: [DispatchSourceSignal] = []
    private nonisolated(unsafe) static var watchdog: DispatchSourceTimer?
    private nonisolated(unsafe) static var heartbeat: Timer?
    private static let background = DispatchQueue(label: "Stance Cursor pointer guard", qos: .userInteractive)

    /// Seconds without a heartbeat from the main thread before the arrow comes back.
    private static let hangLimit = 2.0
    private static let beatInterval = 0.5
    /// Hides are counted so each gets its show; past this many the count is settled first.
    private static let maxHides = 16

    /// Does nothing, leaving the arrow in place, if the window server refuses the request.
    /// Call it again now and then while hidden: it is cheap, and hides the arrow once more if
    /// macOS has brought it back. Main thread only.
    static func hide() {
        state.withLock { hide(&$0) }
    }

    private static func hide(_ s: inout State) {
        guard !s.quitting else { return }
        s.wanted = true
        if s.hides > 0, !isVisible() { return }
        // macOS brought the arrow back by itself, perhaps many times: the hides it dropped
        // still count, so settle them while it shows anyway.
        if s.hides >= maxHides {
            showAll(&s)
        }
        guard s.hides > 0 || allowHidingInBackground(),
              CGDisplayHideCursor(CGMainDisplayID()) == .success
        else { return }
        s.hides += 1
    }

    /// Safe on any thread.
    static func show() {
        let shown = state.withLock { s -> Bool in
            s.wanted = false
            guard s.hides > 0 else { return false }
            showAll(&s)
            return true
        }
        if shown { fputs("pointer restored\n", stderr) }
    }

    private static func showAll(_ s: inout State) {
        for _ in 0..<s.hides { CGDisplayShowCursor(CGMainDisplayID()) }
        s.hides = 0
    }

    /// Whether the arrow is on screen. Looked up by name, as the call is marked as deprecated
    /// but has no replacement.
    private static func isVisible() -> Bool {
        typealias IsVisible = @convention(c) () -> UInt32
        guard let symbol = dlsym(UnsafeMutableRawPointer(bitPattern: -2), "CGCursorIsVisible")
        else { return false }
        return unsafeBitCast(symbol, to: IsVisible.self)() != 0
    }

    private static func now() -> Double { ProcessInfo.processInfo.systemUptime }

    /// Restores the pointer on `exit` and on the signals that would otherwise end the process,
    /// and starts the watchdog. Call once, on the main thread, before the app runs.
    static func restoreOnExit() {
        atexit { SystemPointer.show() }
        signalSources = [SIGTERM, SIGINT, SIGHUP].map { number in
            signal(number, SIG_IGN)
            // Not on the main queue: a hung main thread must not keep the arrow hidden.
            let source = DispatchSource.makeSignalSource(signal: number, queue: background)
            source.setEventHandler { quit() }
            source.resume()
            return source
        }
        startWatchdog()
    }

    /// Runs on the signal queue: the arrow comes back at once, then the app ends, cleanly if the
    /// main thread answers within a second.
    private static func quit() {
        // Armed first: if the main thread is stuck holding the lock, the app still ends.
        background.asyncAfter(deadline: .now() + 1) { _exit(0) }
        state.withLock { $0.quitting = true }
        show()
        DispatchQueue.main.async { exit(0) }
    }

    /// The main thread beats twice a second, on a timer that runs whatever the car is doing
    /// (even with its frames paused); the watchdog shows the arrow when the beats stop while a
    /// hide is held, and the next beat hides it again.
    private static func startWatchdog() {
        let timer = Timer(timeInterval: beatInterval, repeats: true) { _ in SystemPointer.beat() }
        timer.tolerance = 0.1
        RunLoop.main.add(timer, forMode: .common)
        heartbeat = timer

        let dog = DispatchSource.makeTimerSource(queue: background)
        dog.schedule(deadline: .now() + beatInterval, repeating: beatInterval, leeway: .milliseconds(100))
        dog.setEventHandler { SystemPointer.check() }
        dog.resume()
        watchdog = dog
    }

    /// Main thread.
    private static func beat() {
        state.withLock { s in
            if s.watch.beat(at: now()), s.wanted {
                fputs("main thread is back; hiding the pointer again\n", stderr)
                hide(&s)
            }
        }
    }

    /// The watchdog's queue.
    private static func check() {
        state.withLock { s in
            guard s.watch.check(at: now(), holding: s.hides > 0) else { return }
            fputs("main thread stuck for over \(hangLimit) s; showing the pointer\n", stderr)
            showAll(&s)
        }
    }

    /// An app may only hide the pointer while it is in front, unless it sets this private
    /// window server property. Left set until the app ends, when the window server drops it with
    /// the connection.
    private static func allowHidingInBackground() -> Bool {
        typealias Connection = @convention(c) () -> Int32
        typealias SetProperty = @convention(c) (Int32, Int32, CFString, CFTypeRef) -> Int32

        let everywhere = UnsafeMutableRawPointer(bitPattern: -2) // RTLD_DEFAULT
        guard let connection = dlsym(everywhere, "CGSMainConnectionID")
                ?? dlsym(everywhere, "_CGSDefaultConnection"),
              let setProperty = dlsym(everywhere, "CGSSetConnectionProperty")
        else { return false }

        let id = unsafeBitCast(connection, to: Connection.self)()
        let set = unsafeBitCast(setProperty, to: SetProperty.self)
        return set(id, id, "SetsCursorInBackground" as CFString, kCFBooleanTrue) == 0
    }
}
