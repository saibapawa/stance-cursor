import AppKit
import MetalKit
import StanceCore
import StanceRender

/// The car on the stage turns this fast, in radians per second.
private let turnRate = 0.4
/// The stage shows the car at least this many times its chosen size.
private let magnification = 3.0

/// The reactions fired by the preview's buttons, without a mouse to set them off.
struct StageReactions {
    private var time = 0.0
    private var headlightStart = -Double.infinity
    private var amberStart = -Double.infinity
    private var hornStart = -Double.infinity
    private var hazardsStart: Double?
    private var effect = Effect.none
    private var effectStart = 0.0
    private var popupOpen = 0.0
    private var topDown = false
    private var topFold = 0.0

    mutating func headlights() { headlightStart = time }
    mutating func amber() { amberStart = time }
    /// The pop-ups open with the horn; its sound is the caller's to play.
    mutating func horn() { hornStart = time }
    mutating func toggleHazards() { hazardsStart = hazardsStart == nil ? time : nil }
    /// Folds the soft top away, or raises it; its sound is the caller's to play.
    mutating func toggleTop() { topDown.toggle() }
    var hazardsOn: Bool { hazardsStart != nil }
    var topIsDown: Bool { topDown }

    mutating func start(_ effect: Effect) {
        self.effect = effect
        effectStart = time
    }

    mutating func step(dt: Double, beamTarget: CGPoint, reduceMotion: Bool) -> ReactionState {
        time += dt
        var state = ReactionState()

        func brightness(since start: Double) -> Double {
            let left = max(1 - (time - start) / ReactionTiming.flash, 0)
            return reduceMotion ? left : left * left
        }
        state.headlight = brightness(since: headlightStart)
        state.amber = brightness(since: amberStart)
        if state.headlight > 0 || state.amber > 0 { state.beamTarget = beamTarget }

        let open = time - max(headlightStart, hornStart) < ReactionTiming.popupHold
        let travel = dt / ReactionTiming.popupTravel
        popupOpen = open ? min(popupOpen + travel, 1) : max(popupOpen - travel, 0)
        state.popupOpen = popupOpen

        let fold = reduceMotion ? 1 : dt / ReactionTiming.topTravel
        topFold = topDown ? min(topFold + fold, 1) : max(topFold - fold, 0)
        state.topFold = topFold

        if let since = hazardsStart {
            state.hazardsOn = true
            state.hazardLit = Int((time - since) / ReactionTiming.hazardHalfPeriod).isMultiple(of: 2)
        }

        let length = effect == .spinOut ? ReactionTiming.spinOut : ReactionTiming.wheelspin
        if time - effectStart >= length { effect = .none }
        // As in the app, Reduce Motion leaves out the spins.
        if !reduceMotion { state.effect = effect }
        state.effectTime = state.effect == .none ? 0 : time - effectStart
        return state
    }
}


/// A window to look a car over in: every car folder with what is wrong with it, the chosen car
/// turning on a stage, its reactions with the key that fires each, and a way to add cars.
@MainActor
final class PreviewWindow: NSObject, NSWindowDelegate, NSTableViewDataSource, NSTableViewDelegate, MTKViewDelegate {
    private let userCars: URL
    private let sounds: SoundPlayer
    /// The chosen car size, in points.
    private let carPoints: () -> Double

    /// The keys, and whether they work in every app; set by the menu, changed here.
    var keys = KeyBindings.standard { didSet { showKeys() } }
    var keypadControls = false { didSet { keypadBox.state = keypadControls ? .on : .off } }
    /// Told when the keys or the switch change here.
    var onKeysChange: ((KeyBindings, Bool) -> Void)?
    /// Told while a key is being chosen, so that the app's own hot keys let it through.
    var onChoosingKey: ((Bool) -> Void)?

    private let window = NSWindow(
        contentRect: NSRect(x: 0, y: 0, width: 980, height: 640),
        styleMask: [.titled, .closable, .miniaturizable, .resizable], backing: .buffered, defer: false)
    private let table = NSTableView()
    private let stage = MTKView()
    /// Nil on a Mac without Metal.
    private let renderer = MTLCreateSystemDefaultDevice().flatMap { Renderer(device: $0) }
    private let nameLabel = NSTextField(labelWithString: "")
    private let detailLabel = NSTextField(labelWithString: "")
    private let emptyLabel = NSTextField(wrappingLabelWithString: "")
    private let paints = NSPopUpButton()
    private let paintLabel = NSTextField(labelWithString: "Paint")
    private var actionButtons: [KeyAction: NSButton] = [:]
    private var keyButtons: [KeyAction: NSButton] = [:]
    private let keypadBox = NSButton(checkboxWithTitle: "Keypad Controls", target: nil, action: nil)
    private let keyHelp = NSTextField(wrappingLabelWithString: "")
    private let resetKeys = NSButton(title: "Reset Keys", target: nil, action: nil)
    /// The reaction whose key is being chosen.
    private var choosing: KeyAction?
    private var keyMonitor: Any?

    private var folders: [CarCatalog.Folder] = []
    /// The last good car of each folder, by path, so that a car stays on the stage while its
    /// files are being mended.
    private var lastGood: [String: Car] = [:]
    /// The car on the stage.
    private(set) var car: Car?
    private var selectedPath: String?
    private var reactions = StageReactions()
    private var scene: FrameScene?
    private var angle = -Double.pi / 4
    private var lastTime = 0.0
    private var link: CADisplayLink?

    private static let helpText =
        "Works in any app. The keypad won't type numbers while this is on."

    init(userCars: URL, sounds: SoundPlayer, carPoints: @escaping () -> Double) {
        self.userCars = userCars
        self.sounds = sounds
        self.carPoints = carPoints
        super.init()
        window.title = "Preview Cars"
        window.isReleasedWhenClosed = false
        window.delegate = self
        window.contentMinSize = NSSize(width: 900, height: 560)
        build()
        window.center()
    }

    /// Whether key presses should go to this window's car rather than the cursor's.
    var isFront: Bool { window.isVisible && window.isKeyWindow }

    /// Opens the window, showing the car being driven if none was chosen before.
    func show(_ catalog: CarCatalog, driving: Car?, paint: String) {
        if selectedPath == nil { selectedPath = driving?.folder.path }
        update(catalog, driving: driving)
        if paints.itemTitles.contains(paint), link == nil { paints.selectItem(withTitle: paint) }
        if link == nil {
            lastTime = CACurrentMediaTime()
            link = stage.displayLink(target: self, selector: #selector(tick))
            link?.add(to: .main, forMode: .common)
        }
        watchKeys()
        NSApp.activate()
        window.makeKeyAndOrderFront(nil)
    }

    /// Takes in the car folders as they are now. `driving`, the car as it last loaded cleanly,
    /// stands in for its folder if that broke before this window saw it whole.
    func update(_ catalog: CarCatalog, driving: Car? = nil) {
        if let driving { lastGood[driving.folder.path] = driving }
        folders = catalog.folders
        for folder in folders {
            if let car = folder.car { lastGood[folder.url.path] = car }
        }
        if !folders.contains(where: { $0.url.path == selectedPath }) {
            selectedPath = (folders.first { $0.car != nil } ?? folders.first)?.url.path
        }
        table.reloadData()
        if let row = folders.firstIndex(where: { $0.url.path == selectedPath }) {
            table.selectRowIndexes([row], byExtendingSelection: false)
        }
        showSelected()
    }

    private func showSelected() {
        let before = car
        car = selectedPath.flatMap { lastGood[$0] }
        if car?.folder.path != before?.folder.path { reactions = StageReactions() }
        let folder = folders.first { $0.url.path == selectedPath }

        nameLabel.stringValue = car?.spec.name ?? folder?.url.lastPathComponent ?? "No Cars"
        if let problem = folder?.problem {
            detailLabel.stringValue = car == nil ? problem : "Showing the last version that worked. \(problem)"
            detailLabel.textColor = .systemRed
        } else {
            detailLabel.stringValue = car.map { "\($0.spec.category) · \($0.folder.lastPathComponent)" } ?? ""
            detailLabel.textColor = .secondaryLabelColor
        }

        let chosen = paints.titleOfSelectedItem
        paints.removeAllItems()
        paints.addItems(withTitles: car?.spec.paints.map(\.name) ?? [])
        if let chosen, paints.itemTitles.contains(chosen) { paints.selectItem(withTitle: chosen) }
        paints.isEnabled = car != nil
        paintLabel.textColor = car == nil ? .tertiaryLabelColor : .secondaryLabelColor

        for (action, button) in actionButtons {
            button.isEnabled = car != nil && (action != .softTop || car?.body.softTop != nil)
            button.toolTip = action == .softTop && car != nil && car?.body.softTop == nil
                ? "This car has no soft top." : nil
        }
        showToggles()
        stage.isHidden = car == nil
        emptyLabel.isHidden = car != nil
        emptyLabel.stringValue = folders.isEmpty
            ? "No cars yet. Use Add More Cars to put a car folder in."
            : "This car can't be shown until its files are fixed."
    }

    /// Hazards and the soft top stay pressed in while they are on.
    private func showToggles() {
        actionButtons[.hazards]?.state = reactions.hazardsOn ? .on : .off
        actionButtons[.softTop]?.state = reactions.topIsDown ? .on : .off
    }

    // MARK: Building

    private func build() {
        let content = window.contentView!

        // The sidebar: the car folders, and a way to add more.
        let sidebar = NSVisualEffectView()
        sidebar.material = .sidebar
        sidebar.blendingMode = .behindWindow
        let column = NSTableColumn(identifier: .init("folder"))
        table.addTableColumn(column)
        table.headerView = nil
        table.style = .sourceList
        table.usesAutomaticRowHeights = true
        table.columnAutoresizingStyle = .uniformColumnAutoresizingStyle
        table.dataSource = self
        table.delegate = self
        table.setAccessibilityLabel("Cars")
        let list = NSScrollView()
        list.documentView = table
        list.hasVerticalScroller = true
        list.drawsBackground = false
        list.borderType = .noBorder

        let add = NSButton(title: "Add More Cars…", target: self, action: #selector(openFolder))
        add.controlSize = .large
        add.toolTip = "Opens the folder your own cars go in: \(userCars.path)"
        let addNote = NSTextField(wrappingLabelWithString: "If you designed your own, add them!")
        addNote.font = .systemFont(ofSize: NSFont.smallSystemFontSize)
        addNote.textColor = .secondaryLabelColor
        addNote.alignment = .center
        let divider = NSBox()
        divider.boxType = .separator

        // The header: which car, and its paint.
        nameLabel.font = .systemFont(ofSize: 20, weight: .semibold)
        nameLabel.lineBreakMode = .byTruncatingTail
        detailLabel.font = .systemFont(ofSize: NSFont.smallSystemFontSize)
        detailLabel.lineBreakMode = .byTruncatingTail
        detailLabel.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        nameLabel.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        paintLabel.font = .systemFont(ofSize: NSFont.systemFontSize)
        paints.target = self
        paints.setAccessibilityLabel("Paint")

        // The stage: a light-gray floor, which also shows when there is no car to stand on it.
        let floor = NSBox()
        floor.boxType = .custom
        floor.borderWidth = 0
        floor.cornerRadius = 12
        floor.contentViewMargins = .zero
        floor.fillColor = NSColor(white: 0.85, alpha: 1)
        renderer?.prepare(stage)
        stage.clearColor = MTLClearColor(red: 0.85, green: 0.85, blue: 0.85, alpha: 1)
        stage.layer?.isOpaque = true
        stage.wantsLayer = true
        stage.layer?.cornerRadius = 12
        stage.layer?.masksToBounds = true
        stage.delegate = self
        stage.toolTip = "Drag to turn the car."
        // Turns the car by hand, which matters when Reduce Motion holds it still.
        stage.addGestureRecognizer(NSPanGestureRecognizer(target: self, action: #selector(turn)))
        emptyLabel.alignment = .center
        emptyLabel.textColor = NSColor(white: 0.35, alpha: 1)

        // The reactions, each over the key that fires it.
        let tiles = NSStackView(views: KeyAction.allCases.map(tile))
        tiles.distribution = .fillEqually
        tiles.spacing = 10

        keypadBox.target = self
        keypadBox.action = #selector(toggleKeypad)
        keyHelp.stringValue = Self.helpText
        keyHelp.font = .systemFont(ofSize: NSFont.smallSystemFontSize)
        keyHelp.textColor = .secondaryLabelColor
        keyHelp.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        resetKeys.target = self
        resetKeys.action = #selector(resetAllKeys)
        resetKeys.toolTip = "Puts the keys back to Keypad 1 to 7."

        for view in [sidebar, floor, stage, emptyLabel, nameLabel, detailLabel, paintLabel, paints,
                     tiles, keypadBox, keyHelp, resetKeys] as [NSView] {
            view.translatesAutoresizingMaskIntoConstraints = false
            content.addSubview(view)
        }
        for view in [list, divider, add, addNote] as [NSView] {
            view.translatesAutoresizingMaskIntoConstraints = false
            sidebar.addSubview(view)
        }

        let margin: CGFloat = 20
        NSLayoutConstraint.activate([
            sidebar.leadingAnchor.constraint(equalTo: content.leadingAnchor),
            sidebar.topAnchor.constraint(equalTo: content.topAnchor),
            sidebar.bottomAnchor.constraint(equalTo: content.bottomAnchor),
            sidebar.widthAnchor.constraint(equalToConstant: 220),
            list.leadingAnchor.constraint(equalTo: sidebar.leadingAnchor),
            list.trailingAnchor.constraint(equalTo: sidebar.trailingAnchor),
            list.topAnchor.constraint(equalTo: sidebar.topAnchor, constant: 8),
            list.bottomAnchor.constraint(equalTo: divider.topAnchor, constant: -12),
            divider.leadingAnchor.constraint(equalTo: sidebar.leadingAnchor, constant: 12),
            divider.trailingAnchor.constraint(equalTo: sidebar.trailingAnchor, constant: -12),
            divider.bottomAnchor.constraint(equalTo: add.topAnchor, constant: -14),
            add.leadingAnchor.constraint(equalTo: sidebar.leadingAnchor, constant: 14),
            add.trailingAnchor.constraint(equalTo: sidebar.trailingAnchor, constant: -14),
            add.bottomAnchor.constraint(equalTo: addNote.topAnchor, constant: -6),
            addNote.leadingAnchor.constraint(equalTo: add.leadingAnchor),
            addNote.trailingAnchor.constraint(equalTo: add.trailingAnchor),
            addNote.bottomAnchor.constraint(equalTo: sidebar.bottomAnchor, constant: -16),

            nameLabel.leadingAnchor.constraint(equalTo: sidebar.trailingAnchor, constant: margin),
            nameLabel.topAnchor.constraint(equalTo: content.topAnchor, constant: 16),
            nameLabel.trailingAnchor.constraint(lessThanOrEqualTo: paintLabel.leadingAnchor, constant: -16),
            detailLabel.leadingAnchor.constraint(equalTo: nameLabel.leadingAnchor),
            detailLabel.topAnchor.constraint(equalTo: nameLabel.bottomAnchor, constant: 2),
            detailLabel.trailingAnchor.constraint(lessThanOrEqualTo: paintLabel.leadingAnchor, constant: -16),
            paints.trailingAnchor.constraint(equalTo: content.trailingAnchor, constant: -margin),
            paints.centerYAnchor.constraint(equalTo: nameLabel.bottomAnchor),
            paints.widthAnchor.constraint(greaterThanOrEqualToConstant: 170),
            paintLabel.trailingAnchor.constraint(equalTo: paints.leadingAnchor, constant: -8),
            paintLabel.firstBaselineAnchor.constraint(equalTo: paints.firstBaselineAnchor),

            floor.leadingAnchor.constraint(equalTo: nameLabel.leadingAnchor),
            floor.trailingAnchor.constraint(equalTo: paints.trailingAnchor),
            floor.topAnchor.constraint(equalTo: detailLabel.bottomAnchor, constant: 14),
            floor.bottomAnchor.constraint(equalTo: tiles.topAnchor, constant: -18),
            stage.leadingAnchor.constraint(equalTo: floor.leadingAnchor),
            stage.trailingAnchor.constraint(equalTo: floor.trailingAnchor),
            stage.topAnchor.constraint(equalTo: floor.topAnchor),
            stage.bottomAnchor.constraint(equalTo: floor.bottomAnchor),
            emptyLabel.centerXAnchor.constraint(equalTo: floor.centerXAnchor),
            emptyLabel.centerYAnchor.constraint(equalTo: floor.centerYAnchor),
            emptyLabel.widthAnchor.constraint(lessThanOrEqualTo: floor.widthAnchor, constant: -60),

            tiles.leadingAnchor.constraint(equalTo: floor.leadingAnchor),
            tiles.trailingAnchor.constraint(equalTo: floor.trailingAnchor),
            tiles.bottomAnchor.constraint(equalTo: keypadBox.topAnchor, constant: -18),

            keypadBox.leadingAnchor.constraint(equalTo: floor.leadingAnchor),
            keypadBox.bottomAnchor.constraint(equalTo: content.bottomAnchor, constant: -18),
            keyHelp.leadingAnchor.constraint(equalTo: keypadBox.trailingAnchor, constant: 10),
            keyHelp.firstBaselineAnchor.constraint(equalTo: keypadBox.firstBaselineAnchor),
            keyHelp.trailingAnchor.constraint(lessThanOrEqualTo: resetKeys.leadingAnchor, constant: -16),
            resetKeys.trailingAnchor.constraint(equalTo: floor.trailingAnchor),
            resetKeys.centerYAnchor.constraint(equalTo: keypadBox.centerYAnchor),
        ])
        showKeys()
    }

    /// A reaction's button over the key that fires it; clicking the key lets a new one be chosen.
    private func tile(_ action: KeyAction) -> NSView {
        let fire = NSButton(title: action.title, target: self, action: #selector(fireButton))
        fire.tag = KeyAction.allCases.firstIndex(of: action)!
        fire.controlSize = .large
        if action == .hazards || action == .softTop { fire.setButtonType(.pushOnPushOff) }
        actionButtons[action] = fire

        let key = NSButton(title: "", target: self, action: #selector(chooseKey))
        key.tag = fire.tag
        key.bezelStyle = .inline
        key.controlSize = .small
        key.font = .monospacedDigitSystemFont(ofSize: NSFont.smallSystemFontSize, weight: .medium)
        keyButtons[action] = key

        let stack = NSStackView(views: [fire, key])
        stack.orientation = .vertical
        stack.alignment = .centerX
        stack.spacing = 6
        fire.translatesAutoresizingMaskIntoConstraints = false
        fire.widthAnchor.constraint(equalTo: stack.widthAnchor).isActive = true
        return stack
    }

    // MARK: Keys

    private func showKeys() {
        for (action, button) in keyButtons {
            if action == choosing {
                button.title = "Press a key…"
                button.contentTintColor = .controlAccentColor
            } else {
                button.title = keys.key(for: action).flatMap(KeyBindings.name) ?? "No Key"
                button.contentTintColor = keys.key(for: action) == nil ? .tertiaryLabelColor : nil
            }
            button.toolTip = "Click, then press a keypad or function key to fire \(action.title) with it. "
                + "Delete removes the key; Esc keeps it."
            button.setAccessibilityLabel("\(action.title) key")
        }
        resetKeys.isEnabled = keys != .standard
    }

    @objc private func chooseKey(_ sender: NSButton) {
        let action = KeyAction.allCases[sender.tag]
        startChoosing(choosing == action ? nil : action)
    }

    /// Waits for the next key press to become `action`'s key; nil stops waiting.
    func startChoosing(_ action: KeyAction?) {
        choosing = action
        onChoosingKey?(choosing != nil)
        keyHelp.stringValue = choosing == nil
            ? Self.helpText : "Press a keypad or function key. Delete removes the key; Esc keeps it."
        keyHelp.textColor = .secondaryLabelColor
        showKeys()
    }

    /// The reaction whose key is being chosen, if any.
    var choosingKey: KeyAction? { choosing }

    private func stopChoosing(note: String? = nil) {
        choosing = nil
        onChoosingKey?(false)
        keyHelp.stringValue = note ?? Self.helpText
        keyHelp.textColor = note == nil ? .secondaryLabelColor : .systemOrange
        showKeys()
    }

    /// A key pressed in this window: one being chosen, or one that fires a reaction. Returns
    /// whether the key was used, so that it goes no further.
    @discardableResult
    func handleKey(_ keyCode: UInt16) -> Bool {
        if let action = choosing {
            switch keyCode {
            case 0x35: stopChoosing()
            case 0x33, 0x75:
                keys.clear(action)
                stopChoosing()
                onKeysChange?(keys, keypadControls)
            default:
                if keys.set(keyCode, for: action) {
                    stopChoosing()
                    onKeysChange?(keys, keypadControls)
                } else {
                    NSSound.beep()
                    stopChoosing(note: "That key types text. Try a keypad or function key.")
                }
            }
            return true
        }
        guard let action = keys.action(for: keyCode) else { return false }
        fire(action)
        return true
    }

    private func watchKeys() {
        guard keyMonitor == nil else { return }
        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self, event.window === window,
                  event.modifierFlags.intersection([.command, .control, .option]).isEmpty
            else { return event }
            return handleKey(event.keyCode) ? nil : event
        }
    }

    @objc private func toggleKeypad() {
        keypadControls = keypadBox.state == .on
        onKeysChange?(keys, keypadControls)
    }

    @objc private func resetAllKeys() {
        keys = .standard
        stopChoosing()
        onKeysChange?(keys, keypadControls)
    }

    // MARK: The list

    func numberOfRows(in tableView: NSTableView) -> Int { folders.count }

    func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
        let folder = folders[row]
        let folderName = folder.url.lastPathComponent
        let name = NSTextField(labelWithString: folder.car?.spec.name ?? folderName)
        name.font = .systemFont(ofSize: NSFont.systemFontSize, weight: .medium)
        name.lineBreakMode = .byTruncatingTail
        let detail = NSTextField(labelWithString: folder.problem ?? folderName)
        detail.font = .systemFont(ofSize: NSFont.smallSystemFontSize)
        detail.textColor = folder.problem == nil ? .secondaryLabelColor : .systemRed
        detail.lineBreakMode = .byTruncatingTail
        detail.toolTip = folder.problem

        let stack = NSStackView(views: [name, detail])
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 1
        stack.translatesAutoresizingMaskIntoConstraints = false
        let cell = NSTableCellView()
        cell.toolTip = folder.url.path
        cell.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: cell.leadingAnchor, constant: 6),
            stack.trailingAnchor.constraint(equalTo: cell.trailingAnchor, constant: -6),
            stack.topAnchor.constraint(equalTo: cell.topAnchor, constant: 5),
            stack.bottomAnchor.constraint(equalTo: cell.bottomAnchor, constant: -5),
        ])
        return cell
    }

    func tableViewSelectionDidChange(_ notification: Notification) {
        guard folders.indices.contains(table.selectedRow) else { return }
        selectedPath = folders[table.selectedRow].url.path
        showSelected()
    }

    // MARK: The reactions

    /// Fires a reaction on the stage's car, from its button or its key.
    func fire(_ action: KeyAction) {
        guard let car else { return }
        switch action {
        case .headlights: reactions.headlights()
        case .amber: reactions.amber()
        case .hazards: reactions.toggleHazards()
        case .wheelspin: reactions.start(.wheelspin)
        case .spinOut: reactions.start(.spinOut)
        case .horn:
            reactions.horn()
            sounds.play(.horn, pitch: car.spec.hornPitch)
        case .softTop:
            guard car.body.softTop != nil else { return }
            reactions.toggleTop()
            sounds.play(.softTop, pitch: car.spec.hornPitch)
        }
        showToggles()
        // Hazards and the soft top show by staying pressed in.
        if action != .hazards, action != .softTop { flash(actionButtons[action]) }
    }

    /// A key press shows on its button for a moment, so the two read as one.
    private func flash(_ button: NSButton?) {
        guard let button else { return }
        button.highlight(true)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.12) { button.highlight(false) }
    }

    @objc private func fireButton(_ sender: NSButton) {
        fire(KeyAction.allCases[sender.tag])
    }

    @objc private func openFolder() {
        try? FileManager.default.createDirectory(at: userCars, withIntermediateDirectories: true)
        NSWorkspace.shared.open(userCars)
    }

    @objc private func turn(_ pan: NSPanGestureRecognizer) {
        angle += Double(pan.translation(in: stage).x) * 0.01
        pan.setTranslation(.zero, in: stage)
    }

    // MARK: The stage

    @objc private func tick(_ link: CADisplayLink) {
        let now = CACurrentMediaTime()
        let dt = min(now - lastTime, 0.1)
        lastTime = now
        guard let renderer, let car,
              let paint = car.spec.paints.first(where: { $0.name == paints.titleOfSelectedItem })
                ?? car.spec.paints.first
        else { return }
        let reduceMotion = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        renderer.reduceMotion = reduceMotion
        if !reduceMotion { angle += turnRate * dt }

        // Three times its chosen size, or bigger to fill a large stage.
        let length = max(carPoints() * magnification, min(stage.bounds.width, stage.bounds.height) * 0.55)
        // A little below the middle, as the car stands up from its footprint.
        let middle = CGPoint(x: stage.bounds.midX, y: stage.bounds.midY - length * 0.08)
        let pose = CarPose.turntable(middle: middle, angle: angle, length: length)
        // A point on the floor ahead of the nose.
        let ahead = CGPoint(
            x: pose.position.x + 1.3 * length * cos(pose.heading),
            y: pose.position.y + 1.3 * length * sin(pose.heading))
        let next = FrameScene(
            car: car, paint: paint, pose: pose, motion: BodyMotion(),
            reaction: reactions.step(dt: dt, beamTarget: ahead, reduceMotion: reduceMotion),
            pointsPerMeter: length / Double(car.body.bounds.max.y - car.body.bounds.min.y))
        renderer.update(next, dt: dt)
        scene = next
        stage.draw()
    }

    func draw(in view: MTKView) {
        guard let scene else { return }
        renderer?.draw(scene, in: view, center: CGPoint(x: view.bounds.midX, y: view.bounds.midY))
    }

    func mtkView(_ view: MTKView, drawableSizeWillChange size: CGSize) {}

    // MARK: The window

    func windowDidChangeOcclusionState(_ notification: Notification) {
        lastTime = CACurrentMediaTime()
        link?.isPaused = !window.occlusionState.contains(.visible)
    }

    func windowDidResignKey(_ notification: Notification) {
        if choosing != nil { stopChoosing() }
    }

    func windowWillClose(_ notification: Notification) {
        link?.invalidate()
        link = nil
        if let keyMonitor { NSEvent.removeMonitor(keyMonitor) }
        keyMonitor = nil
        if choosing != nil { stopChoosing() }
        reactions = StageReactions()
        showToggles()
    }
}
