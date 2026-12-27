import Foundation

/// The cars found in the car folders: those that load cleanly, and what is wrong with the rest.
public final class CarCatalog {
    /// One car folder, with its car or what is wrong with it.
    public struct Folder {
        public var url: URL
        public var car: Car?
        public var problem: String?
    }

    /// Every car folder, also those whose car another one takes the place of.
    public private(set) var folders: [Folder] = []
    public private(set) var cars: [Car] = []
    public private(set) var errors: [(folder: URL, message: String)] = []

    /// Loads every folder inside each of `roots`, in the order given, then by folder name.
    /// A car with the same id as an earlier one takes its place, so the user's copy of a car wins
    /// over the app's. A root that does not exist holds no cars.
    public init(roots: [URL]) {
        for root in roots {
            let entries = (try? FileManager.default.contentsOfDirectory(
                at: root, includingPropertiesForKeys: [.isDirectoryKey], options: .skipsHiddenFiles)) ?? []
            let found = entries
                .filter { (try? $0.resourceValues(forKeys: [.isDirectoryKey]))?.isDirectory == true }
                .sorted { $0.lastPathComponent < $1.lastPathComponent }
            for folder in found {
                do {
                    let car = try Car.load(folder: folder)
                    self.folders.append(Folder(url: folder, car: car))
                    if let same = cars.firstIndex(where: { $0.spec.id == car.spec.id }) {
                        cars[same] = car
                    } else {
                        cars.append(car)
                    }
                } catch {
                    // `Car.load`'s errors already name the folder.
                    errors.append((folder, "\(error)"))
                    self.folders.append(Folder(url: folder, problem: "\(error)"))
                }
            }
        }
    }

    /// The car to drive now that `current` may have changed on disk. While its folder is there but
    /// broken, or once it is gone with nothing in its place, `current` itself drives on.
    public func successor(to current: Car) -> Car {
        if errors.contains(where: { $0.folder.path == current.folder.path }) { return current }
        // The same folder first, so that a car whose id was edited is still followed.
        return cars.first { $0.folder.path == current.folder.path }
            ?? cars.first { $0.spec.id == current.spec.id }
            ?? current
    }
}
