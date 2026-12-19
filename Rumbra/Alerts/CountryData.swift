import CryptoKit
import Foundation

/// Camera files for countries other than Spain, from the `europe-data` release (docs/europe.md,
/// Contract 1). Only static GETs: no location or identifier leaves the phone.
@MainActor @Observable
final class CountryData {
    struct Entry: Codable {
        let country: String
        let file: String
        let cameras: Int
        let bytes: Int
        let sha256: String
    }
    private struct Manifest: Codable {
        let generated: String
        let countries: [Entry]
    }
    struct Stored: Codable {
        let generated: String
        let cameras: Int
        let sha256: String
        var checked: Date
    }
    private struct State: Codable {
        var stored: [Country: Stored] = [:]
        var declined: Set<Country> = []
    }

    private(set) var stored: [Country: Stored] = [:]
    private(set) var busy: Set<Country> = []
    private(set) var problems: [Country: String] = [:]
    /// Called after a file is added, replaced or deleted.
    var changed: () -> Void = {}
    /// Countries the user deleted: never downloaded again without asking.
    private var declined: Set<Country> = []
    private var attempts: [Country: Date] = [:]
    private var lastCheck = Date.distantPast
    private var manifest: (value: Manifest, fetched: Date)?

    private static let release = URL(string: "https://github.com/alexxtomas/rumbra/releases/download/europe-data/")!
    private static let folder = URL.applicationSupportDirectory.appending(path: "Countries", directoryHint: .isDirectory)
    private static let state = folder.appending(path: "state.json")
    private static let week: TimeInterval = 7 * 86400

    private static var base: URL {
        #if DEBUG
        // Local testing only, e.g. launch with `-countryData file:///path/to/europe/`.
        if let override = UserDefaults.standard.string(forKey: "countryData"), let url = URL(string: override) {
            return url
        }
        #endif
        return release
    }

    init() {
        if let data = try? Data(contentsOf: Self.state), let saved = try? JSONDecoder().decode(State.self, from: data) {
            declined = saved.declined
            stored = saved.stored.filter { country, _ in
                country.downloads && FileManager.default.fileExists(atPath: Self.file(country).path)
            }
        }
        // A country whose policy became `off` keeps no camera data.
        for country in Country.allCases where !country.downloads {
            try? FileManager.default.removeItem(at: Self.file(country))
        }
    }

    /// Downloaded files to merge into the camera index.
    var files: [Country: URL] { Dictionary(uniqueKeysWithValues: stored.keys.map { ($0, Self.file($0)) }) }

    /// Downloads the file of the country being driven in or planned to when it is missing,
    /// and refreshes files older than a week. Failures leave the current data in place.
    func prepare(_ country: Country?) {
        if let country, country.downloads, stored[country] == nil, !declined.contains(country), !busy.contains(country),
           Date().timeIntervalSince(attempts[country] ?? .distantPast) > 600 {
            Task { await download(country) }
        } else {
            Task { await refresh() }
        }
    }

    func download(_ country: Country) async {
        guard country.downloads, !busy.contains(country) else { return }
        busy.insert(country)
        attempts[country] = Date()
        declined.remove(country)
        defer { busy.remove(country) }
        do {
            guard let entry = try await currentManifest().countries.first(where: { $0.country == country.rawValue })
            else {
                problems[country] = "Not published yet"
                return
            }
            try await fetch(entry, for: country)
            problems[country] = nil
            save()
            changed()
        } catch {
            problems[country] = (error as? URLError)?.code == .notConnectedToInternet
                ? "No connection. Rumbra keeps the data it has." : "Download failed. Rumbra keeps the data it has."
            save()
        }
    }

    /// Checks the manifest at most hourly, and only when a file was last checked over a week ago.
    func refresh() async {
        let stale = stored.filter { Date().timeIntervalSince($0.value.checked) > Self.week }.keys
        guard !stale.isEmpty, busy.isEmpty, Date().timeIntervalSince(lastCheck) > 3600 else { return }
        lastCheck = Date()
        guard let manifest = try? await currentManifest() else { return }
        var updated = false
        for country in stale {
            guard let entry = manifest.countries.first(where: { $0.country == country.rawValue }) else { continue }
            if entry.sha256.lowercased() == stored[country]?.sha256 {
                stored[country]?.checked = Date()
                continue
            }
            busy.insert(country)
            if (try? await fetch(entry, for: country)) != nil { updated = true }
            busy.remove(country)
        }
        save()
        if updated { changed() }
    }

    func delete(_ country: Country) {
        try? FileManager.default.removeItem(at: Self.file(country))
        stored[country] = nil
        problems[country] = nil
        declined.insert(country)
        save()
        changed()
    }

    private func currentManifest() async throws -> Manifest {
        if let manifest, Date().timeIntervalSince(manifest.fetched) < 600 { return manifest.value }
        let data = try await get(Self.base.appending(path: "manifest.json"), limit: 1_000_000)
        let value = try JSONDecoder().decode(Manifest.self, from: data)
        manifest = (value, Date())
        return value
    }

    private func fetch(_ entry: Entry, for country: Country) async throws {
        guard entry.file == "\(country.rawValue).json", (1...40_000_000).contains(entry.bytes) else {
            throw URLError(.badServerResponse)
        }
        let data = try await get(Self.base.appending(path: entry.file), limit: entry.bytes)
        let digest = SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
        guard data.count == entry.bytes, digest == entry.sha256.lowercased() else { throw URLError(.cannotDecodeContentData) }
        struct Header: Decodable { let generated: String; let country: String }
        let header = try JSONDecoder().decode(Header.self, from: data)
        guard header.country == country.rawValue else { throw URLError(.cannotDecodeContentData) }
        try FileManager.default.createDirectory(at: Self.folder, withIntermediateDirectories: true)
        let temporary = Self.folder.appending(path: "\(country.rawValue).download")
        let destination = Self.file(country)
        defer { try? FileManager.default.removeItem(at: temporary) }
        try data.write(to: temporary, options: .atomic)
        let cameras = try await Task.detached { try CameraIndex.decode(temporary).cameras.count }.value
        if FileManager.default.fileExists(atPath: destination.path) {
            _ = try FileManager.default.replaceItemAt(destination, withItemAt: temporary)
        } else {
            try FileManager.default.moveItem(at: temporary, to: destination)
        }
        stored[country] = Stored(generated: header.generated, cameras: cameras, sha256: digest, checked: Date())
    }

    private func get(_ url: URL, limit: Int) async throws -> Data {
        let request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 30)
        let (data, response) = try await URLSession.shared.data(for: request)
        if let http = response as? HTTPURLResponse, http.statusCode != 200 { throw URLError(.badServerResponse) }
        guard data.count <= limit else { throw URLError(.dataLengthExceedsMaximum) }
        return data
    }

    private func save() {
        do {
            var folder = Self.folder
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            var values = URLResourceValues()
            values.isExcludedFromBackup = true
            try? folder.setResourceValues(values)
            try JSONEncoder().encode(State(stored: stored, declined: declined)).write(to: Self.state, options: .atomic)
        } catch {}
    }

    private static func file(_ country: Country) -> URL { folder.appending(path: "\(country.rawValue).json") }
}
