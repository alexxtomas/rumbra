import CoreLocation
import MapKit
import SwiftUI

enum Navigator: String, CaseIterable, Identifiable {
    case waze = "Waze", google = "Google Maps", apple = "Apple Maps", radarbot = "Radarbot", local = "Rumbra"
    var id: String { rawValue }
    @MainActor var available: Bool {
        switch self {
        case .waze: UIApplication.shared.canOpenURL(URL(string: "waze://")!)
        case .google: UIApplication.shared.canOpenURL(URL(string: "comgooglemaps://")!)
        // iOS still accepts maps:// after the Maps app is deleted and answers with an alert,
        // so only a setting can tell.
        case .apple: UserDefaults.standard.object(forKey: "appleNavigation") as? Bool ?? true
        case .radarbot: UIApplication.shared.canOpenURL(URL(string: "radarbot://")!)
        case .local: true
        }
    }

    /// Deep link that starts guidance. Radarbot ignores links on iOS and takes a destination only
    /// as a GPX file, so its line is a one-line GPX that the Rumbra Ir shortcut opens in it.
    func link(_ place: Place) -> String? {
        switch self {
        case .waze: "waze://?ll=\(place.id)&navigate=yes"
        case .google: "comgooglemaps://?daddr=\(place.id)&directionsmode=driving"
        case .apple: "maps://?daddr=\(place.id)&dirflg=d"
        case .radarbot:
            "<?xml version=\"1.0\" encoding=\"UTF-8\"?><gpx version=\"1.1\" creator=\"Rumbra\" "
                + "xmlns=\"http://www.topografix.com/GPX/1/1\"><wpt lat=\"\(place.lat)\" lon=\"\(place.lon)\">"
                + "<name>\(Self.xml(place.name))</name></wpt></gpx>"
        case .local: nil
        }
    }

    private static func xml(_ text: String) -> String {
        text.replacing("&", with: "&amp;").replacing("<", with: "&lt;").replacing(">", with: "&gt;")
            .replacing("\"", with: "&quot;").split(whereSeparator: \.isNewline).joined(separator: " ")
    }

    /// The companion stored under `key` in Route settings, "" for none. A single `companions`
    /// switch used to turn both off.
    static func companion(_ key: String, default app: Navigator) -> String {
        UserDefaults.standard.string(forKey: key)
            ?? (UserDefaults.standard.object(forKey: "companions") as? Bool ?? true ? app.rawValue : "")
    }
    /// Opens before the chosen app to warn about cameras.
    static var alerter: Navigator? { Navigator(rawValue: companion("alerter", default: .radarbot)) }
    /// Starts guidance to the same destination behind the chosen app.
    static var guidance: Navigator? { Navigator(rawValue: companion("guidance", default: .waze)) }

    /// Opens this app in front. With companions, the Rumbra Ir shortcut first opens Radarbot as a
    /// camera alerter, never where the start's country bans one, and Waze guiding behind. Radarbot
    /// as the navigator always goes through the shortcut, the only way to hand it the GPX.
    @MainActor
    func open(_ place: Place, from start: CLLocationCoordinate2D?) async -> Bool {
        guard self != .local else { return true }
        guard let link = link(place) else { return false }
        let warn = Navigator.alerter == .radarbot && Navigator.radarbot.available
            && start.flatMap(Country.policy(near:)) != .off
        let guide = Navigator.guidance == .waze && Navigator.waze.available && self != .waze
        let lines = [warn ? "radarbot://" : nil, guide ? Navigator.waze.link(place) : nil, link].compactMap { $0 }
        let url = lines.count > 1 || self == .radarbot ? Shortcut.drive.url(lines) : URL(string: link)
        guard let url else { return false }
        return await UIApplication.shared.open(url)
    }
}

@MainActor @Observable
final class DriveSession: NSObject, @preconcurrency CLLocationManagerDelegate {
    private let manager = CLLocationManager()
    private let voice = Voice()
    let journal = Journal()
    let geometry = try? RoadGeometry()
    var zone: RoadGeometry.Zone?
    var index: CameraIndex?
    var indexError: String?
    let countries = CountryData()
    /// The supported country under the last fix, checked every 30 s.
    var country: Country?
    private var countryCheck = Date.distantPast
    private var reload: Task<Void, Never>?
    var refreshing = false
    var lastRefresh: Date?
    var refreshFailed = false

    func updateAnnouncements(force: Bool = false) async {
        guard !refreshing, index != nil else { return }
        guard force || (UserDefaults.standard.bool(forKey: "autoUpdate")
            && Date().timeIntervalSince(lastRefresh ?? .distantPast) >= 21600) else { return }
        refreshing = true
        defer { refreshing = false }
        do {
            let update = try await Announcements.refresh()
            reloadIndex()
            lastRefresh = update.checked
            refreshFailed = false
        } catch { refreshFailed = true }
    }
    var current: CLLocation? {
        didSet {
            guard let current, current.timestamp.timeIntervalSince(countryCheck) >= 30 else { return }
            countryCheck = current.timestamp
            country = Country.containing(current.coordinate)
            countries.prepare(country)
        }
    }
    var active: Drive? {
        didSet {
            if oldValue == nil, let place = active?.destination { countries.prepare(Country.containing(place.coordinate)) }
        }
    }
    var selectedTab = 0
    var notice: String?
    var nextCamera: Camera?
    var proximity: Double?
    /// Where the drive is, and the strictest policy within 1.5 km of it, for its alerts.
    var driveCountry: Country?
    var drivePolicy = AlertPolicy.full
    var dangerZone = false
    var needsPermission = false
    var lastUpdate = Date.distantPast
    private var arrivals: Date?
    private var previousAlerts: [String: Date] = [:]
    private var lastSound: Date = .distantPast
    private var checkpoint = Date.distantPast
    private var lastCamera: Camera?
    private var countryFix: CLLocation?
    private var silenced = Set<Country>()

    override init() {
        super.init()
        manager.delegate = self
        manager.activityType = .automotiveNavigation
        manager.desiredAccuracy = kCLLocationAccuracyBest
        manager.distanceFilter = kCLDistanceFilterNone
        do {
            index = try CameraIndex.load(adding: [:])
            lastRefresh = Announcements.cached()?.checked
        }
        catch { indexError = error.localizedDescription }
        countries.changed = { [weak self] in self?.reloadIndex() }
        if !countries.stored.isEmpty { reloadIndex() }
        Task { await countries.refresh() }
    }

    /// Rebuilds the index from Spain, its municipal updates and the downloaded countries, off the main thread.
    func reloadIndex() {
        reload?.cancel()
        let files = countries.files
        reload = Task {
            let result = await Task.detached(priority: .userInitiated) { Result { try CameraIndex.load(adding: files) } }.value
            guard !Task.isCancelled else { return }
            switch result {
            case .success(let loaded):
                index = loaded
                indexError = nil
            case .failure(let error):
                if index == nil { indexError = error.localizedDescription }
            }
        }
    }

    var hasPermission: Bool { [.authorizedAlways, .authorizedWhenInUse].contains(manager.authorizationStatus) }

    func locate() {
        if manager.authorizationStatus == .notDetermined {
            manager.requestWhenInUseAuthorization()
        } else if hasPermission {
            if active == nil { manager.requestLocation() }
        } else { needsPermission = true }
    }

    func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        if hasPermission {
            needsPermission = false
            if active == nil { manager.requestLocation() }
        } else if manager.authorizationStatus != .notDetermined {
            current = nil
            if active != nil { finish() }
            needsPermission = true
        }
    }

    func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        if (error as? CLError)?.code == .denied { needsPermission = true }
        else if active == nil { notice = "Location unavailable. Try again outside or select a starting point." }
    }

    func begin(_ destination: Place, estimate: TimeInterval?, predictions: [String: Double]? = nil,
               navigator: Navigator) async {
        guard active == nil else { return }
        guard hasPermission else { locate(); return }
        guard manager.accuracyAuthorization == .fullAccuracy else {
            needsPermission = true
            return
        }
        active = Drive(destination: destination, navigator: navigator.rawValue, estimate: estimate,
                       created: Date(), predictions: predictions)
        resetAlerts()
        arrivals = nil
        checkpoint = .distantPast
        lastUpdate = .distantPast
        manager.allowsBackgroundLocationUpdates = true
        manager.showsBackgroundLocationIndicator = true
        manager.pausesLocationUpdatesAutomatically = false
        manager.startUpdatingLocation()
        if !(await navigator.open(destination, from: current?.coordinate)) {
            notice = "The navigation app couldn’t open. Recording continues in Rumbra."
        }
    }

    func finish(at time: Date = Date()) {
        manager.stopUpdatingLocation()
        manager.allowsBackgroundLocationUpdates = false
        guard var drive = active else { return }
        drive.ended = time
        if let latest = drive.samples.last, latest.date > time {
            drive.stopped = max(0, drive.stopped - latest.date.timeIntervalSince(time))
            drive.samples.removeAll { $0.date > time }
        }
        journal.save(drive)
        active = nil
        zone = nil
        nextCamera = nil
        proximity = nil
        dangerZone = false
        if !drive.samples.isEmpty { selectedTab = 1 }
        else { notice = "No reliable GPS points were received. Nothing was saved." }
    }

    func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        for point in locations where point.horizontalAccuracy >= 0 && point.horizontalAccuracy <= 65 {
            guard abs(point.timestamp.timeIntervalSinceNow) < 30 else { continue }
            current = point
            guard let start = active?.created, point.timestamp >= start else { continue }
            accept(point)
        }
    }

    private func accept(_ point: CLLocation) {
        guard let place = active?.destination else { return }
        let now = point.timestamp
        lastUpdate = now
        active?.record(point)
        let goal = CLLocation(latitude: place.lat, longitude: place.lon)
        if goal.distance(from: point) < 100 && (0..<1.2).contains(point.speed) && (active?.meters ?? 0) > 150 {
            if let arrivals {
                if now.timeIntervalSince(arrivals) >= 90 { finish(at: arrivals); return }
            } else { arrivals = now }
        } else { arrivals = nil }
        if now.timeIntervalSince(checkpoint) >= 20, let active {
            journal.save(active)
            checkpoint = now
        }
        let policy = alertPolicy(at: point)
        guard policy == .full else {
            zone = nil
            nextCamera = nil
            proximity = nil
            if policy == .zones { warnDangerZone(point) } else { dangerZone = false }
            return
        }
        dangerZone = false
        zone = UserDefaults.standard.bool(forKey: "zones") ? geometry?.nearbyZone(point) : nil
        guard let match = index?.approaching(point, geometry: geometry).first else {
            nextCamera = nil
            proximity = nil
            if let zone, previousAlerts[zone.id] == nil, now.timeIntervalSince(lastSound) > 20 {
                previousAlerts[zone.id] = now
                lastSound = now
                active?.alerts += 1
                if spoken { voice.speak(\.stretch) }
            }
            return
        }
        nextCamera = match.camera
        proximity = match.distance
        guard now.timeIntervalSince(lastSound) > 8,
              now.timeIntervalSince(previousAlerts[match.camera.id] ?? .distantPast) > 180 else { return }
        if let previous = lastCamera, previous.kind == match.camera.kind,
           now.timeIntervalSince(lastSound) < 90,
           CLLocation(latitude: previous.lat, longitude: previous.lon)
            .distance(from: CLLocation(latitude: match.camera.lat, longitude: match.camera.lon)) < 100 { return }
        previousAlerts[match.camera.id] = now
        lastCamera = match.camera
        lastSound = now
        active?.alerts += 1
        if spoken {
            let imperial = Units.current.imperial
            voice.speak { $0.camera(match.camera.kind, at: match.distance, imperial: imperial) }
        }
    }

    private var spoken: Bool { UserDefaults.standard.bool(forKey: "spoken") }

    private func resetAlerts() {
        previousAlerts.removeAll()
        lastCamera = nil
        lastSound = .distantPast
        driveCountry = nil
        drivePolicy = .full
        countryFix = nil
        silenced.removeAll()
        dangerZone = false
    }

    /// The policy of the country under the drive, looked up at most every 30 s or 2 km. Entering a
    /// country without camera alerts says so once per drive.
    private func alertPolicy(at point: CLLocation) -> AlertPolicy {
        if countryFix.map({ point.timestamp.timeIntervalSince($0.timestamp) >= 30 || point.distance(from: $0) > 2000 }) ?? true {
            countryFix = point
            driveCountry = Country.containing(point.coordinate)
            drivePolicy = Country.policy(near: point.coordinate) ?? .full
            if drivePolicy == .off, let country = driveCountry,
               silenced.insert(country).inserted, spoken { voice.speak(\.off) }
        }
        return drivePolicy
    }

    /// Only a generic warning, once per zone, never the camera's type or distance. A camera seen
    /// in the last ten minutes does not open a new zone.
    private func warnDangerZone(_ point: CLLocation) {
        guard point.course >= 0, point.speed >= 2.5 else { return }
        let now = point.timestamp
        guard let camera = index?.dangerZone(point) else { dangerZone = false; return }
        defer {
            dangerZone = true
            previousAlerts[camera.id] = now
        }
        guard !dangerZone, now.timeIntervalSince(previousAlerts[camera.id] ?? .distantPast) > 600 else { return }
        lastSound = now
        active?.alerts += 1
        if spoken { voice.speak(\.zone) }
    }

    func previewVoice() { voice.speak(\.preview) }

    #if targetEnvironment(simulator) && DEBUG
    func replay() {
        guard active == nil else { return }
        // Launch with `-replayCountry FR` to replay past a camera of another loaded country.
        let country = Country(rawValue: UserDefaults.standard.string(forKey: "replayCountry") ?? "ES") ?? .spain
        // The replay drives north, so the camera must watch northbound traffic.
        let anchor = index?.cameras.first {
            $0.kind == .light && ($0.country ?? .spain) == country && ($0.bearing.map { $0 < 45 || $0 > 315 } ?? true)
        }
        let lat = anchor?.lat ?? 40.4168
        let lon = anchor?.lon ?? -3.7038
        let goal = Place(name: "\(country.name) · Simulator", detail: "GPS replay", lat: lat + 0.006, lon: lon)
        let start = Date().addingTimeInterval(-240)
        active = Drive(destination: goal, navigator: "Replay", estimate: 145, created: start)
        resetAlerts()
        checkpoint = .distantPast
        arrivals = nil
        for second in 0...240 {
            let coordinate = CLLocationCoordinate2D(latitude: lat - 0.009 + Double(min(second, 150)) * 0.0001, longitude: lon)
            accept(CLLocation(coordinate: coordinate, altitude: 0, horizontalAccuracy: 5, verticalAccuracy: 4,
                              course: 0, courseAccuracy: 2, speed: second < 150 ? 11.1 : 0,
                              speedAccuracy: 0.2, timestamp: start.addingTimeInterval(Double(second))))
        }
    }
    #endif
}
