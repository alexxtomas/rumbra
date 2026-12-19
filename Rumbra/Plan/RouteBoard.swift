import CoreLocation
import SwiftUI

/// The planners Rumbra can ask for a time. Radarbot routes with HERE, so its time comes from
/// HERE's router with live traffic, the same answer Radarbot shows for the same start.
enum Provider: String, CaseIterable, Identifiable, Codable, Sendable {
    case waze = "Waze", google = "Google Maps", apple = "Apple Maps", radarbot = "Radarbot"
    var id: String { rawValue }
    var symbol: String {
        switch self {
        case .waze: "car.fill"
        case .google: "g.circle.fill"
        case .apple: "apple.logo"
        case .radarbot: "dot.radiowaves.left.and.right"
        }
    }
    var navigator: Navigator {
        switch self {
        case .waze: .waze
        case .google: .google
        case .apple: .apple
        case .radarbot: .radarbot
        }
    }
}

struct Estimate: Equatable, Sendable {
    let seconds: Double
    var meters: Double?
    var via: String?
}

/// One destination, every navigator's fastest time. Apple comes from MapKit in the planner,
/// Waze, Google and Radarbot's HERE from their web planners.
@Observable @MainActor
final class RouteBoard {
    static let shared = RouteBoard()

    enum Status: Equatable {
        case loading, ready(Estimate), failed
    }

    private(set) var status: [Provider: Status] = [:]
    private(set) var place: Place?

    var ranked: [(provider: Provider, estimate: Estimate)] {
        Provider.allCases.compactMap { provider in
            if case .ready(let estimate) = status[provider] { return (provider, estimate) }
            return nil
        }.sorted { $0.estimate.seconds < $1.estimate.seconds }
    }
    var best: Provider? { ranked.first?.provider }
    /// Minutes saved by the winner over the runner-up.
    var margin: Int? {
        let times = ranked.map { Int(($0.estimate.seconds / 60).rounded()) }
        return times.count > 1 ? times[1] - times[0] : nil
    }
    var ordered: [Provider] {
        let ready = ranked.map(\.provider)
        return ready + Provider.allCases.filter { !ready.contains($0) }
    }
    var predictions: [String: Double] {
        Dictionary(uniqueKeysWithValues: ranked.map { ($0.provider.rawValue, $0.estimate.seconds) })
    }

    func clear() {
        place = nil
        status = [:]
    }

    /// Resets the board for a new plan. Apple reports through `report`, the rest through `compare`.
    func begin(_ destination: Place) {
        place = destination
        status = Dictionary(uniqueKeysWithValues: Provider.allCases.map { ($0, .loading) })
    }

    func compare(from start: CLLocationCoordinate2D) async {
        guard let destination = place else { return }
        async let waze: Void = fetch(.waze) {
            try await WebRouter.shared.waze(from: start, to: destination.coordinate)
        }
        async let google: Void = fetch(.google) {
            if let key = GoogleRoutes.key() {
                return [try await GoogleRoutes.fastest(from: start, to: destination.coordinate, key: key)]
            }
            return try await WebRouter.shared.google(from: start, to: destination.coordinate)
        }
        async let radarbot: Void = fetch(.radarbot) {
            try await WebRouter.shared.here(from: start, to: destination.coordinate)
        }
        _ = await (waze, google, radarbot)
    }

    func report(_ provider: Provider, _ estimate: Estimate?) {
        guard place != nil else { return }
        status[provider] = estimate.map { .ready($0) } ?? .failed
    }

    private func fetch(_ provider: Provider, _ work: () async throws -> [Estimate]) async {
        do {
            let fastest = try await work().min { $0.seconds < $1.seconds }
            guard !Task.isCancelled else { return }
            status[provider] = fastest.map { .ready($0) } ?? .failed
        } catch {
            guard !Task.isCancelled else { return }
            status[provider] = .failed
        }
    }
}

/// The Rumbra Ir shortcut opens each line of its input in order: a GPX in Radarbot, anything else as a link.
enum Shortcut: String {
    case drive = "Rumbra Ir"

    func url(_ lines: [String]) -> URL? {
        var link = URLComponents(string: "shortcuts://run-shortcut")
        link?.queryItems = [URLQueryItem(name: "name", value: rawValue),
                            URLQueryItem(name: "input", value: "text"),
                            URLQueryItem(name: "text", value: lines.joined(separator: "\n"))]
        let encoded = link?.percentEncodedQuery?.replacingOccurrences(of: "+", with: "%2B")
        link?.percentEncodedQuery = encoded
        return link?.url
    }
}
