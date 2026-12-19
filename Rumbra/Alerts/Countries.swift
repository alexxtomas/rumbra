import CoreLocation

/// The countries Rumbra supports. Spain's camera database ships with the app; the others
/// download theirs, built from OpenStreetMap, on demand. See docs/europe.md and docs/countries.md.
enum Country: String, CaseIterable, Identifiable, Codable, Sendable {
    case spain = "ES", portugal = "PT", france = "FR", italy = "IT", andorra = "AD",
         belgium = "BE", netherlands = "NL", luxembourg = "LU", germany = "DE", austria = "AT",
         switzerland = "CH", ireland = "IE", unitedKingdom = "GB"

    var id: String { rawValue }
    var name: String { Locale.current.localizedString(forRegionCode: rawValue) ?? rawValue }
    var flag: String {
        rawValue.unicodeScalars.compactMap { UnicodeScalar(127_397 + $0.value) }.map(String.init).joined()
    }

    /// What camera alerts may do while driving there, checked in docs/countries.md.
    var policy: AlertPolicy {
        switch self {
        case .germany, .switzerland, .ireland: .off
        case .france, .italy: .zones
        default: .full
        }
    }

    /// Spain ships with the app. Where alerts are off by law Rumbra keeps no camera data at all.
    var downloads: Bool { self != .spain && policy != .off }

    /// The supported country under a coordinate, or nil elsewhere. Borders are accurate to about 1 km;
    /// a point just off the coast counts for the nearest country.
    static func containing(_ coordinate: CLLocationCoordinate2D) -> Country? {
        Borders.shared.country(at: coordinate)
    }

    /// The strictest policy of the country under a coordinate and of any border within 1.5 km,
    /// so imprecise borders never loosen the law. Nil outside supported countries.
    static func policy(near coordinate: CLLocationCoordinate2D) -> AlertPolicy? {
        let nearby = Borders.shared.countries(near: coordinate, within: 0.0135)
        return (nearby + [containing(coordinate)].compactMap { $0 }).map(\.policy).max()
    }
}

/// How far camera alerts may go in a country, following its law.
enum AlertPolicy: String, Codable, Sendable, Comparable {
    /// Camera type, distance and position.
    case full
    /// Only a generic danger-zone warning, never the camera type or exact position.
    case zones
    /// No camera alerts while driving.
    case off

    var summary: String {
        switch self {
        case .full: "Full alerts"
        case .zones: "Danger zones only"
        case .off: "Alerts off by law"
        }
    }

    private var strictness: Int { self == .full ? 0 : self == .zones ? 1 : 2 }
    static func < (a: Self, b: Self) -> Bool { a.strictness < b.strictness }
}

/// Natural Earth 1:10m borders (public domain), simplified by scripts/borders.py into Borders.json.
private struct Borders {
    struct Ring {
        let country: Country
        let south, north, west, east: Double
        let points: [(lat: Double, lon: Double)]

        func contains(_ lat: Double, _ lon: Double) -> Bool {
            guard (south...north).contains(lat), (west...east).contains(lon) else { return false }
            var inside = false
            var previous = points[points.count - 1]
            for point in points {
                if (point.lat > lat) != (previous.lat > lat),
                   lon < (previous.lon - point.lon) * (lat - point.lat) / (previous.lat - point.lat) + point.lon {
                    inside.toggle()
                }
                previous = point
            }
            return inside
        }

        /// Distance to the nearest edge in degrees of latitude, when it is under `limit`.
        func distance(_ lat: Double, _ lon: Double, limit: Double) -> Double? {
            let scale = cos(lat * .pi / 180)
            guard lat > south - limit, lat < north + limit,
                  lon > west - limit / scale, lon < east + limit / scale else { return nil }
            var best = limit
            var previous = points[points.count - 1]
            for point in points {
                let ax = previous.lon * scale, ay = previous.lat, dx = point.lon * scale - ax, dy = point.lat - ay
                let length = dx * dx + dy * dy
                let t = length > 0 ? min(1, max(0, ((lon * scale - ax) * dx + (lat - ay) * dy) / length)) : 0
                best = min(best, hypot(lon * scale - ax - t * dx, lat - ay - t * dy))
                previous = point
            }
            return best < limit ? best : nil
        }
    }

    static let shared = Borders()
    let rings: [Ring]

    init() {
        struct File: Decodable { let countries: [String: [String]] }
        guard let url = Bundle.main.url(forResource: "Borders", withExtension: "json"),
              let file = try? JSONDecoder().decode(File.self, from: Data(contentsOf: url)) else {
            rings = []
            return
        }
        rings = file.countries.flatMap { code, lines -> [Ring] in
            guard let country = Country(rawValue: code) else { return [] }
            return lines.compactMap { line in
                let points = Self.decode(line)
                guard points.count >= 3 else { return nil }
                let lats = points.map(\.lat), lons = points.map(\.lon)
                return Ring(country: country, south: lats.min()!, north: lats.max()!,
                            west: lons.min()!, east: lons.max()!, points: points)
            }
        }
    }

    func country(at coordinate: CLLocationCoordinate2D) -> Country? {
        let lat = coordinate.latitude, lon = coordinate.longitude
        // Even-odd across a country's rings handles holes; the smallest ring wins so enclaves beat hosts.
        var hits = [Country: (count: Int, area: Double)]()
        for ring in rings where ring.contains(lat, lon) {
            let hit = hits[ring.country] ?? (0, .infinity)
            hits[ring.country] = (hit.count + 1, min(hit.area, (ring.north - ring.south) * (ring.east - ring.west)))
        }
        if let inside = hits.filter({ $0.value.count % 2 == 1 }).min(by: { $0.value.area < $1.value.area }) {
            return inside.key
        }
        return rings.compactMap { ring in ring.distance(lat, lon, limit: 0.012).map { (ring.country, $0) } }
            .min { $0.1 < $1.1 }?.0
    }

    func countries(near coordinate: CLLocationCoordinate2D, within limit: Double) -> [Country] {
        Array(Set(rings.filter { $0.distance(coordinate.latitude, coordinate.longitude, limit: limit) != nil }
            .map(\.country)))
    }

    private static func decode(_ encoded: String) -> [(lat: Double, lon: Double)] {
        var bytes = encoded.utf8.makeIterator()
        func component() -> Int? {
            var n = 0, shift = 0
            while let byte = bytes.next(), byte >= 63, byte <= 126, shift <= 30 {
                let value = Int(byte) - 63
                n |= (value & 31) << shift
                if value < 32 { return n & 1 == 0 ? n >> 1 : ~(n >> 1) }
                shift += 5
            }
            return nil
        }
        var lat = 0, lon = 0, result = [(lat: Double, lon: Double)]()
        while let a = component(), let b = component() {
            lat += a
            lon += b
            result.append((Double(lat) / 1e5, Double(lon) / 1e5))
        }
        return result
    }
}
