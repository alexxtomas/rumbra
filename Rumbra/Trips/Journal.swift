import CoreLocation
import Foundation

struct Place: Identifiable, Codable, Hashable {
    let name: String
    let detail: String
    let lat: Double
    let lon: Double
    var id: String { "\(lat),\(lon)" }
    var coordinate: CLLocationCoordinate2D { .init(latitude: lat, longitude: lon) }
}

struct Sample: Codable {
    let lat: Double
    let lon: Double
    let date: Date
    let speed: Double?
    var coordinate: CLLocationCoordinate2D { .init(latitude: lat, longitude: lon) }
    var location: CLLocation { .init(latitude: lat, longitude: lon) }
}

struct Drive: Codable, Identifiable {
    var id = UUID()
    let destination: Place
    let navigator: String
    let estimate: TimeInterval?
    let created: Date
    /// Each navigator's predicted duration when the drive started, keyed by provider name.
    var predictions: [String: Double]? = nil
    var samples = [Sample]()
    var meters = 0.0
    var stopped: TimeInterval = 0
    var peak = 0.0
    var alerts = 0
    var ended: Date?
    var departure: Date { samples.first?.date ?? created }
    var duration: TimeInterval { max(0, (ended ?? samples.last?.date ?? created).timeIntervalSince(departure)) }
    var average: Double { duration > 0 ? meters * 3.6 / duration : 0 }

    mutating func record(_ point: CLLocation) {
        let speed = point.speed >= 0 && point.speedAccuracy >= 0 && point.speedAccuracy < 6
            ? point.speed * 3.6 : nil
        let sample = Sample(lat: point.coordinate.latitude, lon: point.coordinate.longitude,
                            date: point.timestamp, speed: speed)
        if let last = samples.last {
            let dt = point.timestamp.timeIntervalSince(last.date)
            guard dt >= 1 else { return }
            let distance = point.distance(from: last.location)
            guard distance / dt < 85 else { return }
            // Avoid counting location jitter at rest and straight lines across long GPS outages.
            if dt < 60 {
                if (speed ?? distance * 3.6 / dt) < 3 && distance < max(12, point.horizontalAccuracy) {
                    stopped += dt
                } else if distance > 2 {
                    meters += distance
                }
            }
        }
        if let speed, speed < 300 { peak = max(peak, speed) }
        samples.append(sample)
    }
}

@MainActor @Observable
final class Journal {
    private let folder = URL.applicationSupportDirectory.appending(path: "Journeys", directoryHint: .isDirectory)
    private(set) var drives = [Drive]()
    var issue: String?
    var recents: [Place] {
        var seen = Set<String>()
        return Array(drives.map(\.destination).filter { seen.insert($0.id).inserted }.prefix(5))
    }

    init() {
        do {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            var directory = folder
            var values = URLResourceValues()
            values.isExcludedFromBackup = true
            try directory.setResourceValues(values)
            for url in try FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)
                where url.pathExtension == "json" {
                do {
                    var item = try JSONDecoder().decode(Drive.self, from: Data(contentsOf: url))
                    if item.ended == nil { item.ended = item.samples.last?.date ?? item.created }
                    if !item.samples.isEmpty { drives.append(item) }
                } catch { issue = "Some drives could not be opened." }
            }
            drives.sort { $0.departure > $1.departure }
        } catch { issue = error.localizedDescription }
    }

    func save(_ drive: Drive) {
        guard !drive.samples.isEmpty else { return }
        do {
            let data = try JSONEncoder().encode(drive)
            try data.write(to: url(drive), options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
            if drive.ended != nil { drives.insert(drive, at: 0) }
        } catch { issue = error.localizedDescription }
    }

    func delete(_ drive: Drive) {
        do {
            try FileManager.default.removeItem(at: url(drive))
            drives.removeAll { $0.id == drive.id }
        } catch { issue = error.localizedDescription }
    }

    private func url(_ drive: Drive) -> URL { folder.appending(path: drive.id.uuidString + ".json") }
}

func distanceText(_ meters: Double) -> String {
    meters < 1000 ? "\(Int(meters)) m" : (meters / 1000).formatted(.number.precision(.fractionLength(1))) + " km"
}
func timeText(_ seconds: TimeInterval) -> String {
    if seconds < 300 { return seconds < 60 ? "\(Int(seconds)) s" : "\(Int(seconds) / 60) min \(Int(seconds) % 60) s" }
    let minutes = Int((seconds / 60).rounded())
    if minutes < 1 { return "\(Int(seconds)) s" }
    return minutes < 60 ? "\(minutes) min" : "\(minutes / 60) h \(minutes % 60) min"
}
