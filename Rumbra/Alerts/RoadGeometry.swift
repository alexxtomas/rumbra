import MapKit

struct RoadGeometry {
    struct Zone: Identifiable {
        let id: String
        let name: String
        let line: MKPolyline
    }
    private struct Shape: Decodable { let name: String; let line: String }
    private let approaches: [String: [MKMapPoint]]
    let zones: [Zone]

    init() throws {
        func load<T: Decodable>(_ resource: String) throws -> T {
            guard let url = Bundle.main.url(forResource: resource, withExtension: "json") else {
                throw CocoaError(.fileNoSuchFile)
            }
            return try JSONDecoder().decode(T.self, from: Data(contentsOf: url))
        }
        let roads: [String: String] = try load("Roads")
        approaches = roads.mapValues { RoadGeometry.decode($0).map { MKMapPoint($0) } }
        let shapes: [String: Shape] = try load("Stretches")
        zones = shapes.compactMap { id, shape in
            let points = RoadGeometry.decode(shape.line)
            guard points.count > 1 else { return nil }
            return Zone(id: id, name: shape.name, line: MKPolyline(coordinates: points, count: points.count))
        }
    }

    private static func decode(_ encoded: String) -> [CLLocationCoordinate2D] {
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
        var lat = 0, lon = 0, result = [CLLocationCoordinate2D]()
        while let a = component(), let b = component() {
            lat += a
            lon += b
            let c = CLLocationCoordinate2D(latitude: Double(lat) / 1e5, longitude: Double(lon) / 1e5)
            if !CLLocationCoordinate2DIsValid(c) { return [] }
            result.append(c)
        }
        return result
    }

    // Match position to the closest segment, respecting direction only on one-way approaches.
    private func matches(_ point: CLLocation, path: UnsafeBufferPointer<MKMapPoint>, directed: Bool) -> Bool {
        let current = MKMapPoint(point.coordinate)
        let tolerance = max(18, min(35, point.horizontalAccuracy + 10)) * MKMapPointsPerMeterAtLatitude(point.coordinate.latitude)
        let angle = point.course * .pi / 180
        for (a, b) in zip(path, path.dropFirst()) {
            let dx = b.x - a.x, dy = b.y - a.y
            let length = hypot(dx, dy)
            guard length > 0 else { continue }
            let alignment = (dx * sin(angle) - dy * cos(angle)) / length
            guard (directed ? alignment : abs(alignment)) > 0.72 else { continue }
            let t = min(1, max(0, ((current.x - a.x) * dx + (current.y - a.y) * dy) / (length * length)))
            if hypot(current.x - a.x - t * dx, current.y - a.y - t * dy) <= tolerance { return true }
        }
        return false
    }

    func onApproach(_ point: CLLocation, camera: Camera) -> Bool? {
        approaches[camera.id]?.withUnsafeBufferPointer { matches(point, path: $0, directed: true) }
    }

    func nearbyZone(_ point: CLLocation) -> Zone? {
        guard point.course >= 0, point.speed >= 3 else { return nil }
        let current = MKMapPoint(point.coordinate)
        let radius = 40 * MKMapPointsPerMeterAtLatitude(point.coordinate.latitude)
        return zones.first { zone in
            guard zone.line.boundingMapRect.insetBy(dx: -radius, dy: -radius).contains(current) else { return false }
            return matches(point, path: .init(start: zone.line.points(), count: zone.line.pointCount), directed: false)
        }
    }
}
