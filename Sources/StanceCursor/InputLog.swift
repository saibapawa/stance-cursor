import AppKit
import StanceCore

/// Temporary `--input-log` mode, until the overlay exists: hides the arrow, draws the pointer glyph
/// in its place and prints what the sampler reads.
@MainActor
final class InputLog: NSObject {
    private static let side = 128.0

    private let sampler = InputSampler()
    private let glyph = PointerGlyph()
    private let panel = NSPanel(
        contentRect: NSRect(x: 0, y: 0, width: side, height: side),
        styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
    private var lastPoint: CGPoint?

    func start() {
        setvbuf(stdout, nil, _IOLBF, 0)
        panel.level = .screenSaver
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        panel.backgroundColor = .clear
        panel.isOpaque = false
        panel.hasShadow = false
        panel.ignoresMouseEvents = true
        panel.contentView?.wantsLayer = true
        panel.contentView?.layer?.addSublayer(glyph.layer)
        panel.orderFrontRegardless()

        sampler.start()
        RunLoop.main.add(
            Timer(timeInterval: 1.0 / 60, target: self, selector: #selector(tick),
                  userInfo: nil, repeats: true),
            forMode: .common)
        SystemPointer.hide()
    }

    @objc private func tick() {
        let m = sampler.sample()
        let center = Self.side / 2
        panel.setFrameOrigin(NSPoint(x: m.p.x - center, y: m.p.y - center))
        glyph.update(at: CGPoint(x: center, y: center), scale: panel.backingScaleFactor)
        log(m)
    }

    private func log(_ m: MouseSample) {
        var fields: [String] = []
        if m.p != lastPoint {
            lastPoint = m.p
            fields.append("p=(\(Int(m.p.x)), \(Int(m.p.y))) screen=\(m.screen)")
        }
        let flags = [
            ("left", m.left), ("right", m.right), ("other", m.other),
            ("volumeChanged", m.volumeChanged), ("appLaunching", m.appLaunching),
            ("typed", m.typed), ("menuOpen", m.menuOpen),
        ]
        fields += flags.filter(\.1).map(\.0)
        let downs = [("leftDowns", m.leftDowns), ("rightDowns", m.rightDowns), ("otherDowns", m.otherDowns)]
        fields += downs.filter { $0.1 > 0 }.map { "\($0.0)=\($0.1)" }
        if m.scroll != 0 { fields.append("scroll=\(m.scroll)") }
        if !fields.isEmpty { print(fields.joined(separator: " ")) }
    }
}
