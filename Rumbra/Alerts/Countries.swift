import CoreLocation

/// The countries Rumbra supports. Spain's camera database ships with the app; the others
/// download theirs, built from OpenStreetMap, on demand. See docs/europe.md.
enum Country: String, CaseIterable, Identifiable, Codable, Sendable {
    case spain = "ES", portugal = "PT", france = "FR", italy = "IT", andorra = "AD",
         belgium = "BE", netherlands = "NL", luxembourg = "LU", germany = "DE", austria = "AT",
         switzerland = "CH", ireland = "IE", unitedKingdom = "GB"

    var id: String { rawValue }
    var name: String { Locale.current.localizedString(forRegionCode: rawValue) ?? rawValue }
    var flag: String {
        rawValue.unicodeScalars.compactMap { UnicodeScalar(127_397 + $0.value) }.map(String.init).joined()
    }

    /// What camera alerts may do while driving there.
    var policy: AlertPolicy {
        switch self {
        case .switzerland, .germany: .off
        case .france: .zones
        default: .full
        }
    }

    /// The supported country under a coordinate, or nil elsewhere.
    static func containing(_ coordinate: CLLocationCoordinate2D) -> Country? {
        // Placeholder until real borders land: coarse boxes, smallest countries first.
        let boxes: [(Country, ClosedRange<Double>, ClosedRange<Double>)] = [
            (.andorra, 42.43...42.66, 1.41...1.79), (.luxembourg, 49.44...50.19, 5.73...6.53),
            (.belgium, 49.49...51.51, 2.54...6.41), (.netherlands, 50.75...53.56, 3.36...7.23),
            (.switzerland, 45.82...47.81, 5.96...10.49), (.austria, 46.37...49.02, 9.53...17.16),
            (.ireland, 51.42...55.39, -10.48 ... -5.99), (.portugal, 36.96...42.15, -9.53 ... -6.19),
            (.unitedKingdom, 49.86...60.86, -8.65...1.77), (.germany, 47.27...55.06, 5.87...15.04),
            (.italy, 36.62...47.09, 6.63...18.52), (.spain, 35.95...43.79, -9.30...3.32),
            (.france, 41.33...51.09, -5.14...9.56),
        ]
        return boxes.first { $0.1.contains(coordinate.latitude) && $0.2.contains(coordinate.longitude) }?.0
    }
}

/// How far camera alerts may go in a country, following its law.
enum AlertPolicy: String, Codable, Sendable {
    /// Camera type, distance and position.
    case full
    /// Only a generic danger-zone warning, never the camera type or exact position.
    case zones
    /// No camera alerts while driving.
    case off
}
