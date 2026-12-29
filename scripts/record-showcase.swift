// Records a part of the main display showing only the wallpaper and Stance Cursor's own windows,
// with Stance Cursor's sound, for showcase clips. Desktop icons, widgets, other apps' windows
// and the pointer are left out of the picture without changing any setting.
//
//   swiftc -O scripts/record-showcase.swift -o build/record-showcase
//   build/record-showcase --list
//   build/record-showcase out.mov <seconds> <x> <y> <width> <height> [scale]
//
// x, y, width and height are display points from the top-left of the main display. Needs the
// Screen Recording permission for the app that runs it (macOS asks the first time).
import AVFoundation
import Foundation
import ScreenCaptureKit

/// Apps whose windows draw the desktop picture.
let wallpaperOwners: Set<String> = ["com.apple.WindowManager", "com.apple.wallpaper.agent"]
let carApp = "StanceCursor"

final class Recorder: NSObject, SCRecordingOutputDelegate, SCStreamDelegate {
    let done = DispatchSemaphore(value: 0)
    func recordingOutputDidFinishRecording(_ output: SCRecordingOutput) { done.signal() }
    func recordingOutput(_ output: SCRecordingOutput, didFailWithError error: any Error) {
        fputs("recording failed: \(error)\n", stderr)
        done.signal()
    }
    func stream(_ stream: SCStream, didStopWithError error: any Error) {
        fputs("stream stopped: \(error)\n", stderr)
        done.signal()
    }
}

func main() async throws {
    let args = CommandLine.arguments
    let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
    guard let display = content.displays.first(where: { CGDisplayIsMain($0.displayID) != 0 }) else {
        fputs("no main display\n", stderr); exit(1)
    }
    if args.count > 1, args[1] == "--list" {
        print("display \(display.width)x\(display.height) points")
        for w in content.windows where w.windowLayer < 0 || w.owningApplication?.applicationName == carApp {
            print(w.windowLayer, w.owningApplication?.bundleIdentifier ?? "-", w.title ?? "", w.frame)
        }
        return
    }
    guard args.count >= 7, let seconds = Double(args[2]),
          let x = Double(args[3]), let y = Double(args[4]), let w = Double(args[5]), let h = Double(args[6])
    else { fputs("usage: record-showcase out.mov seconds x y width height [scale]\n", stderr); exit(2) }
    let scale = args.count > 7 ? Double(args[7]) ?? 1.5 : 1.5

    let apps = content.applications.filter {
        wallpaperOwners.contains($0.bundleIdentifier) || $0.applicationName == carApp
    }
    guard apps.contains(where: { $0.applicationName == carApp }) else {
        fputs("Stance Cursor is not running\n", stderr); exit(1)
    }
    // Leave out every app except the car and the apps that draw the desktop picture. Finder (desktop
    // icons) and Notification Center (widgets) are left out with the rest.
    let others = content.applications.filter {
        !wallpaperOwners.contains($0.bundleIdentifier) && $0.applicationName != carApp
    }
    let filter = SCContentFilter(display: display, excludingApplications: others, exceptingWindows: [])

    let config = SCStreamConfiguration()
    config.sourceRect = CGRect(x: x, y: y, width: w, height: h)
    config.width = Int((w * scale).rounded())
    config.height = Int((h * scale).rounded())
    config.showsCursor = false
    config.minimumFrameInterval = CMTime(value: 1, timescale: 60)
    config.capturesAudio = true
    config.excludesCurrentProcessAudio = true
    config.sampleRate = 48000
    config.channelCount = 2
    config.queueDepth = 6

    let recorder = Recorder()
    let stream = SCStream(filter: filter, configuration: config, delegate: recorder)
    let out = SCRecordingOutputConfiguration()
    let url = URL(fileURLWithPath: args[1])
    try? FileManager.default.removeItem(at: url)
    out.outputURL = url
    out.outputFileType = .mov
    out.videoCodecType = .h264
    let recording = SCRecordingOutput(configuration: out, delegate: recorder)
    try stream.addRecordingOutput(recording)
    try await stream.startCapture()
    print(String(format: "record start %.3f", Date().timeIntervalSince1970))
    try await Task.sleep(for: .seconds(seconds))
    try await stream.stopCapture()
    try await Task.sleep(for: .seconds(1.5))
    print("wrote \(url.path) \(config.width)x\(config.height)")
}

try await main()
