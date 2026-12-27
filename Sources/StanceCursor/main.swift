import AppKit
import StanceCore

final class AppDelegate: NSObject, NSApplicationDelegate {
    var appMenu: AppMenu?

    func applicationWillTerminate(_ notification: Notification) {
        appMenu?.stop()
        SystemPointer.show()
    }
}

// For car makers: `--check-cars [folder]` loads every car in `folder` (or in the app's and the
// user's car folders), prints one line per car, and exits 0 only when every car loads cleanly.
if let flag = CommandLine.arguments.firstIndex(of: "--check-cars") {
    var roots: [URL]
    if flag + 1 < CommandLine.arguments.count, !CommandLine.arguments[flag + 1].hasPrefix("--") {
        roots = [URL(fileURLWithPath: CommandLine.arguments[flag + 1])]
    } else {
        let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        roots = [Bundle.main.resourceURL?.appendingPathComponent("Cars"),
                 support.appendingPathComponent("Stance Cursor/Cars")].compactMap { $0 }
    }
    let catalog = CarCatalog(roots: roots)
    for folder in catalog.folders {
        if let car = folder.car {
            print("ok      \(car.spec.id) (\(car.spec.name)) in \(folder.url.path)")
        } else {
            print("broken  \(folder.url.path): \(folder.problem ?? "unknown problem")")
        }
    }
    print("\(catalog.cars.count) car(s) ready, \(catalog.errors.count) broken")
    exit(catalog.errors.isEmpty && !catalog.cars.isEmpty ? 0 : 1)
}

// `--selftest [folder]` drives every car (the app's, or those in `folder`) through a scripted
// pointer off screen, without touching the real one, and exits 0 only when every check passes.
if let flag = CommandLine.arguments.firstIndex(of: "--selftest") {
    var folder: URL?
    if flag + 1 < CommandLine.arguments.count, !CommandLine.arguments[flag + 1].hasPrefix("--") {
        folder = URL(fileURLWithPath: CommandLine.arguments[flag + 1])
    }
    exit(SelfTest.run(cars: folder) ? 0 : 1)
}

let app = NSApplication.shared
app.setActivationPolicy(.accessory)
let delegate = AppDelegate()
app.delegate = delegate
SystemPointer.restoreOnExit()

let inputLog = CommandLine.arguments.contains("--input-log") ? InputLog() : nil
inputLog?.start()

// For developers: `--car <folder>` drives that car at once.
// With `--demo drive` or `--demo still` it follows a scripted pointer and leaves the arrow alone.
var overlay: Overlay?
if let flag = CommandLine.arguments.firstIndex(of: "--car"), flag + 1 < CommandLine.arguments.count {
    do {
        let car = try Car.load(folder: URL(fileURLWithPath: CommandLine.arguments[flag + 1]))
        guard let made = Overlay() else {
            fputs("This Mac cannot draw the car (no Metal).\n", stderr)
            exit(1)
        }
        if let flag = CommandLine.arguments.firstIndex(of: "--demo"), flag + 1 < CommandLine.arguments.count {
            made.demo = Overlay.Demo(rawValue: CommandLine.arguments[flag + 1])
        }
        // `--fps 30` tries the economy rate used when Smooth Motion is off.
        if let flag = CommandLine.arguments.firstIndex(of: "--fps"), flag + 1 < CommandLine.arguments.count {
            made.smoothMotion = CommandLine.arguments[flag + 1] != "30"
        }
        made.start(car: car, paint: car.spec.paints[0], size: 46)
        overlay = made
    } catch {
        fputs("\(error)\n", stderr)
        exit(1)
    }
}

// Without a developer flag, the app proper: the menu, the saved settings and the installed cars.
var devStatusItem: NSStatusItem?
if overlay == nil, inputLog == nil {
    let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        .appendingPathComponent("Stance Cursor")
    // Somewhere for the user to drop cars.
    let userCars = support.appendingPathComponent("Cars")
    try? FileManager.default.createDirectory(at: userCars, withIntermediateDirectories: true)
    let resources = Bundle.main.resourceURL
    delegate.appMenu = AppMenu(
        roots: [resources?.appendingPathComponent("Cars"), userCars].compactMap { $0 },
        settingsFile: support.appendingPathComponent("settings.json"),
        soundsFolder: resources?.appendingPathComponent("Sounds"))
    // For developers: `--preview` opens the preview window at once.
    if CommandLine.arguments.contains("--preview") {
        DispatchQueue.main.async { delegate.appMenu?.showPreview() }
    }
} else {
    // A developer run only needs a way to quit.
    let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
    item.button?.image = NSImage(systemSymbolName: "car.fill", accessibilityDescription: "Stance Cursor")
    let menu = NSMenu()
    menu.addItem(withTitle: "Quit Stance Cursor", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
    item.menu = menu
    devStatusItem = item
}

app.run()
