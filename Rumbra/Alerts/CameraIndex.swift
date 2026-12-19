import AVFoundation
import CoreLocation
import SwiftUI

struct Camera: Identifiable, Codable {
    enum Kind: String, CaseIterable, Codable {
        case fixed, section, mobile, recurring, light, other, reported
        var title: String {
            switch self {
            case .fixed: "Fixed cameras"
            case .section: "Average speed"
            case .mobile: "Announced zones"
            case .recurring: "Frequent mobile radar"
            case .light: "Red lights"
            case .other: "Trailer sites"
            case .reported: "Mapper reports"
            }
        }
        var spoken: String {
            switch self {
            case .fixed: "Radar fijo"
            case .section: "Punto de radar de tramo"
            case .mobile: "Zona de vigilancia anunciada"
            case .recurring: "Zona habitual de radar móvil"
            case .light: "Semáforo con cámara"
            case .other: "Zona de radar remolque"
            case .reported: "Posible radar señalado"
            }
        }
        var symbol: String {
            switch self {
            case .fixed: "camera.fill"
            case .section: "arrow.left.and.right"
            case .mobile: "scope"
            case .recurring: "binoculars.fill"
            case .light: "light.beacon.max.fill"
            case .other: "box.truck.fill"
            case .reported: "mappin.and.ellipse"
            }
        }
        var enabled: Bool { UserDefaults.standard.object(forKey: rawValue) as? Bool ?? true }
    }
    let id: String
    let lat: Double
    let lon: Double
    let kind: Kind
    let name: String
    let source: String
    let limit: Int?
    let bearing: Double?
    let expires: Date?
    /// Set when the index loads; absent from the data files.
    var country: Country?
    var coordinate: CLLocationCoordinate2D { .init(latitude: lat, longitude: lon) }
}

struct CameraIndex: Codable {
    struct Source: Identifiable, Codable {
        let id: String
        let credit: String
        let url: String
    }
    /// Spain's bundled snapshot date.
    let generated: String
    var cameras: [Camera]
    let sources: [Source]
    /// The countries whose data is loaded, Spain first.
    var countries: [Country] = []
    private enum CodingKeys: String, CodingKey { case generated, cameras, sources }

    static func bundled() throws -> Self {
        guard let url = Bundle.main.url(forResource: "Spain", withExtension: "json") else {
            throw CocoaError(.fileNoSuchFile)
        }
        return try decode(url)
    }

    static func decode(_ url: URL) throws -> Self {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return try decoder.decode(Self.self, from: Data(contentsOf: url))
    }

    /// Bundled Spain with its cached municipal updates, plus downloaded country files. A file that
    /// fails to decode is skipped, so Spain always loads.
    static func load(adding files: [Country: URL]) throws -> Self {
        let base = try bundled()
        let spain = Announcements.cached()?.merged(with: base) ?? base
        var cameras = spain.cameras.map { camera in
            var camera = camera
            camera.country = .spain
            return camera
        }
        var sources = spain.sources
        var countries = [Country.spain]
        for (country, url) in files.sorted(by: { $0.key.name < $1.key.name }) where country != .spain {
            guard let file = try? decode(url) else { continue }
            cameras += file.cameras.map { camera in
                var camera = camera
                camera.country = country
                return camera
            }
            let known = Set(sources.map(\.id))
            sources += file.sources.filter { !known.contains($0.id) }
            countries.append(country)
        }
        return CameraIndex(generated: spain.generated, cameras: cameras, sources: sources, countries: countries)
    }

    /// "Spain, France" or "3 countries", for the offline alerts label.
    var coverage: String {
        countries.count <= 2 ? countries.map(\.name).joined(separator: ", ")
            : String(localized: "\(countries.count) countries")
    }

    func approaching(_ point: CLLocation, geometry: RoadGeometry?) -> [(camera: Camera, distance: Double)] {
        guard point.course >= 0, point.speed >= 2.5 else { return [] }
        let limit = min(900, max(180, point.speed * 23))
        let lat = point.coordinate.latitude, lon = point.coordinate.longitude
        let factor = cos(lat * .pi / 180)
        var matches: [(Camera, Double)] = []
        func difference(_ a: Double, _ b: Double) -> Double {
            abs((a - b + 540).truncatingRemainder(dividingBy: 360) - 180)
        }
        for camera in cameras where abs(camera.lat - lat) < 0.01 && abs(camera.lon - lon) < 0.016 {
            let north = (camera.lat - lat) * 111_195
            let east = (camera.lon - lon) * 111_195 * factor
            let distance = hypot(north, east)
            guard distance < limit, distance > 12,
                  camera.bearing.map({ difference($0, point.course) < 60 }) ?? true,
                  camera.expires.map({ $0 > Date() }) ?? true,
                  camera.kind.enabled else { continue }
            if let aligned = geometry?.onApproach(point, camera: camera) {
                guard aligned, difference(atan2(east, north) * 180 / .pi, point.course) < 80 else { continue }
            } else if difference(atan2(east, north) * 180 / .pi, point.course) >= (distance > 250 ? 14 : 27) {
                continue
            }
            matches.append((camera, distance))
        }
        return matches.sorted { $0.1 < $1.1 }
    }
}

@MainActor
final class Voice: NSObject, AVSpeechSynthesizerDelegate {
    private let synthesizer = AVSpeechSynthesizer()
    private let session = AVAudioSession.sharedInstance()

    func speak(_ message: String) {
        guard !synthesizer.isSpeaking else { return }
        synthesizer.delegate = self
        do {
            try session.setCategory(.playback, mode: .voicePrompt, options: [.duckOthers, .mixWithOthers])
            try session.setActive(true)
        } catch { return }
        let speech = AVSpeechUtterance(string: message)
        speech.voice = AVSpeechSynthesisVoice(language: "es-ES")
        synthesizer.speak(speech)
    }

    nonisolated func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didFinish utterance: AVSpeechUtterance) {
        Task { @MainActor in
            try? self.session.setActive(false, options: .notifyOthersOnDeactivation)
        }
    }
}
