import AppKit
import MetalKit
import StanceCore
import StanceRender

/// The car on the stage turns this fast, in radians per second.
private let turnRate = 0.4
/// The stage shows the car this many times its chosen size.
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
/// turning on a stage, and buttons for its reactions.
@MainActor
final class PreviewWindow: NSObject, NSWindowDelegate, NSTableViewDataSource, NSTableViewDelegate, MTKViewDelegate {
    private let userCars: URL
    private let sounds: SoundPlayer
    /// The chosen car size, in points.
    private let carPoints: () -> Double

    private let window = NSWindow(
        contentRect: NSRect(x: 0, y: 0, width: 820, height: 500),
        styleMask: [.titled, .closable, .miniaturizable, .resizable], backing: .buffered, defer: false)
    private let table = NSTableView()
    private let stage = MTKView()
    /// Nil on a Mac without Metal.
    private let renderer = MTLCreateSystemDefaultDevice().flatMap { Renderer(device: $0) }
    private let paints = NSPopUpButton()
    private var buttons: [NSButton] = []
    private var hazardsButton = NSButton()
    private var topButton = NSButton()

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

    init(userCars: URL, sounds: SoundPlayer, carPoints: @escaping () -> Double) {
        self.userCars = userCars
        self.sounds = sounds
        self.carPoints = carPoints
        super.init()
        window.title = "Preview Cars"
        window.isReleasedWhenClosed = false
        window.delegate = self
        window.contentMinSize = NSSize(width: 820, height: 380)
        build()
        window.center()
    }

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
        if car?.folder.path != before?.folder.path {
            reactions = StageReactions()
            hazardsButton.state = .off
        }
        let chosen = paints.titleOfSelectedItem
        paints.removeAllItems()
        paints.addItems(withTitles: car?.spec.paints.map(\.name) ?? [])
        if let chosen, paints.itemTitles.contains(chosen) { paints.selectItem(withTitle: chosen) }
        buttons.forEach { $0.isEnabled = car != nil }
        topButton.isEnabled = car?.body.softTop != nil
        paints.isEnabled = car != nil
        stage.isHidden = car == nil
    }

    private func build() {
        let column = NSTableColumn(identifier: .init("folder"))
        table.addTableColumn(column)
        table.headerView = nil
        table.usesAutomaticRowHeights = true
        table.columnAutoresizingStyle = .uniformColumnAutoresizingStyle
        table.dataSource = self
        table.delegate = self
        let list = NSScrollView()
        list.documentView = table
        list.hasVerticalScroller = true
        list.borderType = .bezelBorder

        let open = NSButton(title: "Open Cars Folder", target: self, action: #selector(openFolder))

        func button(_ title: String, _ action: Selector) -> NSButton {
            let button = NSButton(title: title, target: self, action: action)
            buttons.append(button)
            return button
        }
        hazardsButton = button("Hazards", #selector(fireHazards))
        hazardsButton.setButtonType(.pushOnPushOff)
        topButton = button("Soft Top", #selector(fireTop))
        let controls = NSStackView(views: [
            button("Headlights", #selector(fireHeadlights)), button("Amber", #selector(fireAmber)),
            hazardsButton, button("Wheelspin", #selector(fireWheelspin)),
            button("Spin-out", #selector(fireSpinOut)), button("Horn", #selector(fireHorn)), topButton, paints,
        ])

        // The light-gray floor, which also shows when there is no car to stand on it.
        let floor = NSBox()
        floor.boxType = .custom
        floor.borderWidth = 0
        floor.contentViewMargins = .zero
        floor.fillColor = NSColor(white: 0.85, alpha: 1)
        renderer?.prepare(stage)
        stage.clearColor = MTLClearColor(red: 0.85, green: 0.85, blue: 0.85, alpha: 1)
        stage.layer?.isOpaque = true
        stage.delegate = self
        // Turns the car by hand, which matters when Reduce Motion holds it still.
        stage.addGestureRecognizer(NSPanGestureRecognizer(target: self, action: #selector(turn)))

        let content = window.contentView!
        for view in [list, open, floor, stage, controls] as [NSView] {
            view.translatesAutoresizingMaskIntoConstraints = false
            content.addSubview(view)
        }
        NSLayoutConstraint.activate([
            list.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: 12),
            list.topAnchor.constraint(equalTo: content.topAnchor, constant: 12),
            list.widthAnchor.constraint(equalToConstant: 200),
            list.bottomAnchor.constraint(equalTo: open.topAnchor, constant: -10),
            open.leadingAnchor.constraint(equalTo: list.leadingAnchor),
            open.bottomAnchor.constraint(equalTo: content.bottomAnchor, constant: -12),

            floor.leadingAnchor.constraint(equalTo: list.trailingAnchor, constant: 12),
            floor.trailingAnchor.constraint(equalTo: content.trailingAnchor, constant: -12),
            floor.topAnchor.constraint(equalTo: list.topAnchor),
            floor.bottomAnchor.constraint(equalTo: list.bottomAnchor),
            stage.leadingAnchor.constraint(equalTo: floor.leadingAnchor),
            stage.trailingAnchor.constraint(equalTo: floor.trailingAnchor),
            stage.topAnchor.constraint(equalTo: floor.topAnchor),
            stage.bottomAnchor.constraint(equalTo: floor.bottomAnchor),

            controls.leadingAnchor.constraint(equalTo: floor.leadingAnchor),
            controls.trailingAnchor.constraint(lessThanOrEqualTo: floor.trailingAnchor),
            controls.centerYAnchor.constraint(equalTo: open.centerYAnchor),
        ])
    }

    // MARK: The list

    func numberOfRows(in tableView: NSTableView) -> Int { folders.count }

    func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
        let folder = folders[row]
        let text = NSMutableAttributedString(
            string: folder.url.lastPathComponent + "\n",
            attributes: [.font: NSFont.boldSystemFont(ofSize: NSFont.systemFontSize)])
        text.append(NSAttributedString(
            string: folder.problem ?? folder.car?.spec.name ?? "",
            attributes: [.font: NSFont.systemFont(ofSize: NSFont.smallSystemFontSize)]))
        text.addAttribute(
            .foregroundColor, value: folder.problem == nil ? NSColor.labelColor : .systemRed,
            range: NSRange(location: 0, length: text.length))

        let label = NSTextField(wrappingLabelWithString: "")
        label.attributedStringValue = text
        label.isSelectable = false
        label.translatesAutoresizingMaskIntoConstraints = false
        label.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        let cell = NSTableCellView()
        cell.toolTip = folder.url.path
        cell.addSubview(label)
        NSLayoutConstraint.activate([
            label.leadingAnchor.constraint(equalTo: cell.leadingAnchor, constant: 2),
            label.trailingAnchor.constraint(equalTo: cell.trailingAnchor, constant: -2),
            label.topAnchor.constraint(equalTo: cell.topAnchor, constant: 4),
            label.bottomAnchor.constraint(equalTo: cell.bottomAnchor, constant: -4),
        ])
        return cell
    }

    func tableViewSelectionDidChange(_ notification: Notification) {
        guard folders.indices.contains(table.selectedRow) else { return }
        selectedPath = folders[table.selectedRow].url.path
        showSelected()
    }

    // MARK: The buttons

    @objc private func fireHeadlights() { reactions.headlights() }
    @objc private func fireAmber() { reactions.amber() }
    @objc private func fireHazards() { reactions.toggleHazards() }
    @objc private func fireWheelspin() { reactions.start(.wheelspin) }
    @objc private func fireSpinOut() { reactions.start(.spinOut) }

    @objc private func fireHorn() {
        guard let car else { return }
        reactions.horn()
        sounds.play(.horn, pitch: car.spec.hornPitch)
    }

    @objc private func fireTop() {
        guard let car else { return }
        reactions.toggleTop()
        sounds.play(.softTop, pitch: car.spec.hornPitch)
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

        let length = carPoints() * magnification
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

    func windowWillClose(_ notification: Notification) {
        link?.invalidate()
        link = nil
        reactions = StageReactions()
        hazardsButton.state = .off
    }
}
