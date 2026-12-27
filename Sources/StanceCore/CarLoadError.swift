/// Why a car could not be loaded. `description` is one sentence fit to show the user.
public enum CarLoadError: Error, CustomStringConvertible {
    /// The path that was looked for.
    case missingFile(String)
    /// The file's path followed by what is wrong with it.
    case badJSON(String)
    case outOfRange(field: String, value: Double, allowed: ClosedRange<Double>)
    case noPaint
    /// The color text that is not six hex digits.
    case badColor(String)
    /// What is wrong with the car's 3D body.
    case body(String)
    /// Any of the above, with the name of the car folder it happened in.
    indirect case inCar(folder: String, underlying: CarLoadError)

    public var description: String {
        switch self {
        case .missingFile(let path):
            "The car file \(path) was not found."
        case .badJSON(let detail):
            "The car file \(detail)."
        case .outOfRange(let field, let value, let allowed):
            "In car.json, \(field) is \(number(value)) but must be from "
                + "\(number(allowed.lowerBound)) to \(number(allowed.upperBound))."
        case .noPaint:
            "In car.json, paints is empty, so add at least one paint."
        case .badColor(let color):
            "In car.json, the paints color \"\(color)\" must be six hex digits without a #."
        case .body(let detail):
            "The car body could not be loaded: \(detail)."
        case .inCar(let folder, let underlying):
            "\(folder): \(underlying.description)"
        }
    }

    /// Writes -15.0 as −15, with a true minus sign.
    private func number(_ value: Double) -> String {
        var text = String(value)
        if text.hasSuffix(".0") { text.removeLast(2) }
        return text.replacingOccurrences(of: "-", with: "\u{2212}")
    }
}
