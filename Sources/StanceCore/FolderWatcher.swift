import Foundation

/// A change is reported once things have been quiet for this long, in seconds.
private let quietTime = 0.2

/// Watches a car folder root: the root itself, each car folder and the files a car is read from. A
/// watched folder tells of entries coming and going but not of edits inside its files, so the files
/// are watched too, and all of it is watched afresh after each change.
@MainActor
public final class FolderWatcher {
    private let url: URL
    private var onChange: (() -> Void)?
    /// Not isolated so that `deinit` can cancel them, which a source allows from any thread.
    private nonisolated(unsafe) var sources: [any DispatchSourceFileSystemObject] = []
    private var pending: DispatchWorkItem?

    /// Calls `onChange` on the main queue, shortly after something under `url` changes.
    public init(url: URL, onChange: @escaping () -> Void) {
        self.url = url
        self.onChange = onChange
        watch()
    }

    deinit {
        sources.forEach { $0.cancel() }
    }

    /// Stops watching. `onChange` is not called again.
    public func stop() {
        onChange = nil
        pending?.cancel()
        unwatch()
    }

    private func watch() {
        unwatch()
        var paths = [url]
        if !FileManager.default.fileExists(atPath: url.path) {
            // Watched for the folder to be made.
            paths = [url.deletingLastPathComponent()]
        } else if let entries = FileManager.default.enumerator(
            at: url, includingPropertiesForKeys: [.isDirectoryKey], options: .skipsHiddenFiles) {
            // Only what a car is read from, as a GUI app may hold only 256 files open.
            for case let entry as URL in entries {
                if entries.level == 1 {
                    if (try? entry.resourceValues(forKeys: [.isDirectoryKey]))?.isDirectory == true {
                        paths.append(entry)
                    }
                } else {
                    let name = entry.lastPathComponent.lowercased()
                    if name == "car.json" || name.hasPrefix("body.") { paths.append(entry) }
                    entries.skipDescendants()
                }
            }
        }
        sources = paths.compactMap { path in
            let file = open(path.path, O_EVTONLY)
            guard file >= 0 else { return nil }
            let source = DispatchSource.makeFileSystemObjectSource(
                fileDescriptor: file, eventMask: [.write, .extend, .delete, .rename, .link, .revoke],
                queue: .main)
            source.setEventHandler { [weak self] in self?.changed() }
            source.setCancelHandler { close(file) }
            source.resume()
            return source
        }
    }

    private func unwatch() {
        sources.forEach { $0.cancel() }
        sources = []
    }

    private func changed() {
        pending?.cancel()
        let work = DispatchWorkItem { [weak self] in
            guard let self else { return }
            // Watched again first, so that nothing changed while `onChange` reads is missed.
            watch()
            onChange?()
        }
        pending = work
        DispatchQueue.main.asyncAfter(deadline: .now() + quietTime, execute: work)
    }
}
