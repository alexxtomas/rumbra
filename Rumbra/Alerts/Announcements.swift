import Foundation

/// Only short-lived municipal schedules change in place. The app always keeps its bundled inventory.
struct Announcements: Codable {
    let checked: Date
    let generated: Date
    let zones: [Camera]
    let providers: [CameraIndex.Source]

    private static let base = URL(string: "https://geiserx.github.io/radares-anunciados-ha/")!
    private static let cache = URL.cachesDirectory.appending(path: "municipal.json")
    private static let allowed = Set(["murcia", "leon", "donostia_movil"])

    static func cached() -> Self? {
        guard let data = try? Data(contentsOf: cache) else { return nil }
        return try? JSONDecoder().decode(Self.self, from: data)
    }

    private static func fetch(_ file: String) async throws -> [String: Any] {
        let request = URLRequest(url: base.appending(path: file), cachePolicy: .reloadIgnoringLocalCacheData,
                                 timeoutInterval: 20)
        let (data, response) = try await URLSession.shared.data(for: request)
        guard (response as? HTTPURLResponse)?.statusCode == 200,
              data.count <= 16_000_000, response.url?.host == base.host,
              let object = try JSONSerialization.jsonObject(with: data) as? [String: Any]
        else { throw URLError(.cannotParseResponse) }
        return object
    }

    static func refresh() async throws -> Self {
        let status = try await fetch("status.json")
        let format = ISO8601DateFormatter()
        guard let stamp = status["generated"] as? String, let generated = format.date(from: stamp),
              (-600...129600).contains(-generated.timeIntervalSinceNow),
              let sources = status["sources"] as? [[String: Any]] else { throw URLError(.badServerResponse) }
        let current = Set(sources.filter { $0["status"] as? String == "ok" }
            .compactMap { $0["source"] as? String }).intersection(allowed)
        guard !current.isEmpty else { throw URLError(.resourceUnavailable) }
        let feed = try await fetch("feed.geojson")
        guard let features = feed["features"] as? [[String: Any]], features.count == status["features"] as? Int
        else { throw URLError(.cannotParseResponse) }
        let day = DateFormatter()
        day.locale = Locale(identifier: "en_US_POSIX")
        day.timeZone = TimeZone(identifier: "Europe/Madrid")
        day.dateFormat = "yyyy-MM-dd"
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = day.timeZone
        let now = Date()
        var credits = [String: CameraIndex.Source]()
        var streets = [String: [Camera]]()
        var ids = Set<String>()
        for item in features {
            guard let p = item["properties"] as? [String: Any], let source = p["source"] as? String,
                  current.contains(source), p["kind"] as? String == "mobile_announced",
                  p["active"] as? Bool == true, let id = item["id"] as? String, ids.insert(id).inserted,
                  let start = p["valid_from"] as? String, let end = p["valid_to"] as? String,
                  let from = day.date(from: start), let until = day.date(from: end),
                  let expiry = calendar.date(byAdding: .day, value: 1, to: until),
                  from <= now, now < expiry, expiry.timeIntervalSince(from) <= 32 * 86400,
                  let geo = item["geometry"] as? [String: Any], geo["type"] as? String == "Point",
                  let xy = geo["coordinates"] as? [Double], xy.count >= 2,
                  (27...44).contains(xy[1]), (-19...5).contains(xy[0]),
                  let name = p["name"] as? String, let credit = p["attribution"] as? String,
                  let url = p["url"] as? String, URL(string: url)?.scheme == "https"
            else { continue }
            credits[source] = .init(id: source, credit: credit + " · \(start) – \(end)", url: url)
            let label = "Zona anunciada · " + name.replacingOccurrences(of: "Radar anunciado ", with: "")
            streets["\(source)|\(name)|\(start)|\(end)", default: []].append(
                Camera(id: id, lat: xy[1], lon: xy[0], kind: .mobile, name: label, source: source,
                       limit: nil, bearing: nil, expires: expiry))
        }
        let zones = streets.values.compactMap { points -> Camera? in
            let lat = points.reduce(0) { $0 + $1.lat } / Double(points.count)
            let lon = points.reduce(0) { $0 + $1.lon } / Double(points.count)
            func d(_ p: Camera) -> Double { hypot(p.lat - lat, (p.lon - lon) * cos(lat * .pi / 180)) }
            return points.min { d($0) < d($1) }
        }
        let result = Self(checked: now, generated: generated, zones: zones, providers: Array(credits.values))
        guard generated >= cached()?.generated ?? .distantPast else { throw URLError(.badServerResponse) }
        try JSONEncoder().encode(result).write(to: cache, options: .atomic)
        return result
    }

    func merged(with inventory: CameraIndex) -> CameraIndex {
        guard generated >= ISO8601DateFormatter().date(from: inventory.generated) ?? .distantPast else { return inventory }
        let staticPoints = inventory.cameras.filter { $0.kind != .mobile }
        let credits = inventory.sources.filter { !Self.allowed.contains($0.id) } + providers
        return CameraIndex(generated: inventory.generated, cameras: staticPoints + zones, sources: credits)
    }
}
