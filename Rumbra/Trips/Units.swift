import Foundation

/// Distance and speed units. Automatic follows the region: miles and mph in the UK and the US.
enum Units: String, CaseIterable, Identifiable {
    case automatic, kilometres, miles
    static let key = "units"
    static var current: Units { UserDefaults.standard.string(forKey: key).flatMap(Units.init) ?? .automatic }

    var id: String { rawValue }
    var title: String {
        switch self {
        case .automatic: String(localized: "Automatic (\(Units.region.title))")
        case .kilometres: String(localized: "Kilometres")
        case .miles: String(localized: "Miles")
        }
    }
    private static var region: Units { Locale.current.measurementSystem == .metric ? .kilometres : .miles }
    var imperial: Bool { (self == .automatic ? Units.region : self) == .miles }

    /// "745 m" and "90.9 km", or yards below a tenth of a mile and "56.5 mi".
    func distance(_ meters: Double) -> String {
        if imperial {
            let miles = meters / 1609.344
            return miles < 0.1 ? "\(Int(meters / 0.9144)) yd"
                : miles.formatted(.number.precision(.fractionLength(1))) + " mi"
        }
        return meters < 1000 ? "\(Int(meters)) m"
            : (meters / 1000).formatted(.number.precision(.fractionLength(1))) + " km"
    }

    func speed(_ kmh: Double) -> String { "\(Int(value(kmh).rounded())) \(speedUnit)" }
    /// A speed in km/h converted to the shown unit.
    func value(_ kmh: Double) -> Double { imperial ? kmh / 1.609344 : kmh }
    var speedUnit: String { imperial ? "mph" : "km/h" }
}

func distanceText(_ meters: Double) -> String { Units.current.distance(meters) }
