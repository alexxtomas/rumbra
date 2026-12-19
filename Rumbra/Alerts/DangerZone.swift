import CoreLocation

extension CameraIndex {
    /// How far before a camera a generic danger zone starts. France uses about 300 m in town, 2 km
    /// on roads and 4 km on motorways; speed stands in for the road type.
    static func dangerReach(speed: CLLocationSpeed) -> CLLocationDistance {
        speed * 3.6 <= 60 ? 300 : speed * 3.6 <= 100 ? 2000 : 4000
    }

    /// The nearest enabled camera in a corridor ahead, within a danger zone's reach.
    func dangerZone(_ point: CLLocation) -> Camera? {
        guard point.course >= 0, point.speed >= 2.5 else { return nil }
        let reach = Self.dangerReach(speed: point.speed)
        let lat = point.coordinate.latitude, lon = point.coordinate.longitude
        let factor = cos(lat * .pi / 180)
        let box = reach / 111_195
        func difference(_ a: Double, _ b: Double) -> Double {
            abs((a - b + 540).truncatingRemainder(dividingBy: 360) - 180)
        }
        var nearest: (camera: Camera, distance: Double)?
        for camera in cameras where abs(camera.lat - lat) < box && abs(camera.lon - lon) < box / factor {
            let north = (camera.lat - lat) * 111_195
            let east = (camera.lon - lon) * 111_195 * factor
            let distance = hypot(north, east)
            let off = difference(atan2(east, north) * 180 / .pi, point.course)
            guard distance < reach, distance > 12, distance < nearest?.distance ?? .infinity,
                  off < 60, distance * sin(off * .pi / 180) < max(100, reach / 5),
                  camera.bearing.map({ difference($0, point.course) < 60 }) ?? true,
                  camera.expires.map({ $0 > Date() }) ?? true,
                  camera.kind.enabled else { continue }
            nearest = (camera, distance)
        }
        return nearest?.camera
    }
}
