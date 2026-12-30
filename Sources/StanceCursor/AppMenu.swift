import AppKit
import Carbon.HIToolbox
import StanceCore

/// The menu bar item: holds the saved settings and puts them into effect on the car and the sounds.
@MainActor
final class AppMenu: NSObject {
    /// The car folder roots; the user's own is the last.
    private let roots: [URL]
    private var catalog: CarCatalog
    /// The chosen car as it last loaded cleanly, which drives on while its files are broken.
    private var current: Car?
    private var watchers: [FolderWatcher] = []
    private var preview: PreviewWindow?
    private let settingsFile: URL
    private var settings: Settings
    /// Nil on a Mac without Metal.
    private let overlay = Overlay()
    private let sounds: SoundPlayer
    private let statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)

    /// The chosen car and paint; nil when no car is installed.
    private var selection: (car: Car, paint: CarSpec.Paint)? {
        guard let car = current,
              let paint = car.spec.paints.first(where: { $0.name == settings.paintName })
        else { return nil }
        return (car, paint)
    }

    private var canDrive: Bool { overlay != nil && selection != nil }

    init(roots: [URL], settingsFile: URL, soundsFolder: URL?) {
        self.roots = roots
        catalog = CarCatalog(roots: roots)
        self.settingsFile = settingsFile
        settings = Settings.load(from: settingsFile)
        sounds = SoundPlayer(folder: soundsFolder)
        super.init()

        reportProblems()
        if overlay == nil { fputs("This Mac cannot draw the car (no Metal).\n", stderr) }
        if settings.reconcile(with: catalog.cars.map(\.spec)) { settings.save(to: settingsFile) }
        current = catalog.cars.first { $0.spec.id == settings.carId }

        overlay?.onSound = { [weak self] cue in
            guard let self, let car = selection?.car else { return }
            sounds.play(cue, pitch: car.spec.hornPitch)
        }
        sounds.enabled = settings.sounds
        overlay?.smoothMotion = settings.smoothMotion
        overlay?.topDown = settings.topDown
        overlay?.onTopChange = { [weak self] down in
            guard let self else { return }
            settings.topDown = down
            settings.save(to: settingsFile)
        }
        // Also when the car starts off, so that turning it on finds its sounds ready.
        readySounds()
        statusItem.button?.image = NSImage(systemSymbolName: "car.fill", accessibilityDescription: "Stance Cursor")

        let status = Hotkey.register(
            id: 1, keyCode: kVK_ANSI_V, modifiers: controlKey | optionKey | cmdKey
        ) { [weak self] in self?.toggle() }
        if status != noErr { fputs("The shortcut could not be registered (error \(status)).\n", stderr) }

        applyKeys()
        if settings.enabled { start() }
        rebuild()
        watchers = roots.map { root in
            FolderWatcher(url: root) { [weak self] in self?.reload() }
        }
    }

    private func reportProblems() {
        for error in catalog.errors { fputs("\(error.message)\n", stderr) }
    }

    /// Loads the car folders again after a change to them.
    private func reload() {
        let before = selection
        let saved = settings
        catalog = CarCatalog(roots: roots)
        fputs("Cars reloaded: \(catalog.cars.count) ready, \(catalog.errors.count) with problems.\n", stderr)
        reportProblems()

        if let car = current {
            let next = catalog.successor(to: car)
            current = next
            settings.carId = next.spec.id
            if !next.spec.paints.contains(where: { $0.name == settings.paintName }) {
                settings.paintName = next.spec.paints[0].name
            }
        } else {
            _ = settings.reconcile(with: catalog.cars.map(\.spec))
            current = catalog.cars.first { $0.spec.id == settings.carId }
        }
        if settings != saved { settings.save(to: settingsFile) }

        if let (car, paint) = selection,
           before?.car.spec != car.spec || before?.paint != paint
            || before?.car.body.parts != car.body.parts || before?.car.body.popups != car.body.popups {
            readySounds()
            // The first car to turn up starts, if the car is meant to be on.
            if before == nil, settings.enabled { start() } else { overlay?.setCar(car, paint: paint) }
        }
        rebuild()
        preview?.update(catalog)
    }

    @objc func showPreview() {
        let window = preview ?? PreviewWindow(
            userCars: roots[roots.count - 1], sounds: sounds,
            carPoints: { [weak self] in self?.settings.size.points ?? Settings.Size.medium.points })
        preview = window
        window.keys = settings.keyBindings
        window.keypadControls = settings.keypadControls
        window.onKeysChange = { [weak self] keys, on in
            guard let self else { return }
            settings.keyBindings = keys
            settings.keypadControls = on
            applyKeys()
            save()
        }
        window.onChoosingKey = { [weak self] choosing in self?.applyKeys(paused: choosing) }
        window.show(catalog, driving: current, paint: settings.paintName)
    }

    /// Registers the reaction keys while Keypad Controls is on. `paused` lets every key through,
    /// while one is being chosen in the Preview window.
    private func applyKeys(paused: Bool = false) {
        for (i, action) in KeyAction.allCases.enumerated() {
            let id = UInt32(100 + i)
            guard settings.keypadControls, !paused, let key = settings.keyBindings.key(for: action) else {
                Hotkey.unregister(id: id)
                continue
            }
            let status = Hotkey.register(id: id, keyCode: Int(key), modifiers: 0) { [weak self] in
                self?.fire(action)
            }
            if status != noErr { fputs("The \(action.title) key could not be registered (error \(status)).\n", stderr) }
        }
    }

    /// A reaction key goes to the Preview window's car while that window is in front, else to the cursor's.
    private func fire(_ action: KeyAction) {
        if let preview, preview.isFront {
            preview.fire(action)
        } else {
            overlay?.trigger(action)
        }
    }

    @objc private func toggleKeypadControls() {
        settings.keypadControls.toggle()
        preview?.keypadControls = settings.keypadControls
        applyKeys()
        save()
    }

    /// Takes the car away and gives the arrow back.
    func stop() {
        overlay?.stop()
    }

    /// Turns the car on or off. Does nothing with no car to drive.
    @objc func toggle() {
        guard canDrive else { return }
        settings.enabled.toggle()
        if settings.enabled { start() } else { stop() }
        save()
    }

    private func readySounds() {
        guard let car = selection?.car else { return }
        sounds.carHasPopups = car.spec.popups
        sounds.prepare(pitch: car.spec.hornPitch)
    }

    private func start() {
        guard let (car, paint) = selection else { return }
        overlay?.start(car: car, paint: paint, size: settings.size.points)
    }

    private func save() {
        settings.save(to: settingsFile)
        rebuild()
    }

    /// Puts a change of car or paint on screen.
    private func repaint() {
        guard let (car, paint) = selection else { return }
        readySounds()
        overlay?.setCar(car, paint: paint)
        save()
    }

    @objc private func chooseCar(_ item: NSMenuItem) {
        guard let id = item.representedObject as? String,
              let car = catalog.cars.first(where: { $0.spec.id == id })
        else { return }
        current = car
        let spec = car.spec
        settings.carId = spec.id
        if !spec.paints.contains(where: { $0.name == settings.paintName }) {
            settings.paintName = spec.paints[0].name
        }
        repaint()
    }

    @objc private func choosePaint(_ item: NSMenuItem) {
        guard let name = item.representedObject as? String else { return }
        settings.paintName = name
        repaint()
    }

    @objc private func chooseSize(_ item: NSMenuItem) {
        guard let size = (item.representedObject as? String).flatMap(Settings.Size.init) else { return }
        settings.size = size
        // The car's length is set when it starts.
        if settings.enabled { start() }
        save()
    }

    @objc private func toggleSmoothMotion() {
        settings.smoothMotion.toggle()
        overlay?.smoothMotion = settings.smoothMotion
        save()
    }

    @objc private func toggleSounds() {
        settings.sounds.toggle()
        sounds.enabled = settings.sounds
        save()
    }

    private func rebuild() {
        let menu = NSMenu()
        menu.autoenablesItems = false

        // The key is also handled by the menu, as hot keys are not delivered while a menu is open.
        let on = item("On", #selector(toggle), checked: settings.enabled && canDrive)
        on.keyEquivalent = "v"
        on.keyEquivalentModifierMask = [.control, .option, .command]
        on.isEnabled = canDrive
        menu.addItem(on)
        menu.addItem(.separator())

        var cars = catalog.cars.map { car in
            item(car.spec.name, #selector(chooseCar), checked: car.folder == selection?.car.folder,
                 value: car.spec.id)
        }
        if cars.isEmpty {
            let none = item("No cars installed", nil)
            none.isEnabled = false
            cars = [none]
        }
        menu.addItem(submenu("Car", cars))

        let paints = (selection?.car.spec.paints ?? []).map {
            item($0.name, #selector(choosePaint), checked: $0.name == settings.paintName, value: $0.name)
        }
        let paint = submenu("Paint", paints)
        paint.isEnabled = !paints.isEmpty
        menu.addItem(paint)

        menu.addItem(submenu("Size", Settings.Size.allCases.map {
            item($0.rawValue.capitalized, #selector(chooseSize), checked: $0 == settings.size, value: $0.rawValue)
        }))
        menu.addItem(item("Sounds", #selector(toggleSounds), checked: settings.sounds))
        menu.addItem(item("Smooth Motion (60 fps)", #selector(toggleSmoothMotion), checked: settings.smoothMotion))
        let keypad = item("Keypad Controls", #selector(toggleKeypadControls), checked: settings.keypadControls)
        keypad.toolTip = "Fires the car's lights, horn and more from keypad keys in any app. "
            + "Change the keys in Preview Cars."
        menu.addItem(keypad)
        menu.addItem(.separator())

        menu.addItem(item("Preview Cars…", #selector(showPreview)))
        menu.addItem(.separator())

        let quit = NSMenuItem(
            title: "Quit Stance Cursor", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        menu.addItem(quit)
        statusItem.menu = menu
    }

    private func item(_ title: String, _ action: Selector?, checked: Bool = false, value: String? = nil) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: action, keyEquivalent: "")
        item.target = self
        item.state = checked ? .on : .off
        item.representedObject = value
        return item
    }

    private func submenu(_ title: String, _ items: [NSMenuItem]) -> NSMenuItem {
        let menu = NSMenu()
        menu.autoenablesItems = false
        items.forEach(menu.addItem)
        let parent = NSMenuItem(title: title, action: nil, keyEquivalent: "")
        parent.submenu = menu
        return parent
    }
}
