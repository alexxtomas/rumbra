import CoreLocation
import UIKit
import WebKit

/// Reads Waze, Google Maps and HERE traffic estimates from their public web planners in hidden
/// WebKit views, the same pages a browser shows. No navigator opens and no key is needed.
@MainActor
final class WebRouter {
    static let shared = WebRouter()
    private var views: [Provider: WKWebView] = [:]
    private static let agent = "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.2 Safari/605.1.15"

    enum Failure: Error { case timeout, rejected(Int) }

    func waze(from start: CLLocationCoordinate2D, to end: CLLocationCoordinate2D) async throws -> [Estimate] {
        let view = web(.waze)
        if view.url?.host() != "www.waze.com" {
            view.load(URLRequest(url: URL(string: "https://www.waze.com/live-map/directions")!))
        }
        try await wait(view, until: "return !!(window.grecaptcha && grecaptcha.enterprise && grecaptcha.enterprise.execute)")
        // The live map signs each routing request with an invisible reCAPTCHA token.
        let script = """
        const tag = document.querySelector('script[src*="recaptcha/enterprise.js"]');
        const key = (tag && new URL(tag.src).searchParams.get("render")) || "6Lf4WdUqAAAAAEUYUvzyLYIkO3PoFAqi8ZHGiDLW";
        const token = await new Promise((resolve, reject) => grecaptcha.enterprise.ready(() =>
            grecaptcha.enterprise.execute(key, {action: "api"}).then(resolve, reject)));
        const response = await fetch("/live-map/api/user-drive?geo_env=row", {
            method: "POST",
            headers: {"Content-Type": "application/json; charset=UTF-8", "X-Recaptcha-Token": token},
            body: JSON.stringify({from: {y: fromLat, x: fromLon}, to: {y: toLat, x: toLon}, nPaths: 3,
                                  useCase: "LIVEMAP_PLANNING", interval: 15, arriveAt: false})
        });
        return JSON.stringify({status: response.status, body: await response.text()});
        """
        let output = try await view.callAsyncJavaScript(script, arguments: [
            "fromLat": start.latitude, "fromLon": start.longitude, "toLat": end.latitude, "toLon": end.longitude
        ], in: nil, contentWorld: .page) as? String
        struct Reply: Decodable { let status: Int; let body: String }
        struct Routes: Decodable {
            struct Alternative: Decodable {
                struct Route: Decodable { let routeName: String?; let totalSeconds: Double; let totalLength: Double? }
                let response: Route
            }
            let alternatives: [Alternative]
        }
        let reply = try JSONDecoder().decode(Reply.self, from: Data((output ?? "").utf8))
        guard (200..<300).contains(reply.status) else { throw Failure.rejected(reply.status) }
        return try JSONDecoder().decode(Routes.self, from: Data(reply.body.utf8)).alternatives.map {
            Estimate(seconds: $0.response.totalSeconds, meters: $0.response.totalLength,
                     via: $0.response.routeName.map(Self.wazeName))
        }
    }

    func google(from start: CLLocationCoordinate2D, to end: CLLocationCoordinate2D) async throws -> [Estimate] {
        let view = web(.google)
        let target = String(format: "%.6f,%.6f", end.latitude, end.longitude)
        let path = String(format: "%.6f,%.6f/", start.latitude, start.longitude) + target
        view.load(URLRequest(url: URL(string: "https://www.google.com/maps/dir/\(path)/data=!4m2!4m1!3e0?hl=es")!))
        // Rejects the EU consent page if shown, then reads the driving trips once listed.
        let script = """
        if (location.host.startsWith("consent.")) {
            const button = [...document.querySelectorAll("button, input[type=submit]")]
                .find(b => /rechazar todo|reject all/i.test(b.innerText || b.value || ""));
            if (button) button.click();
            return "";
        }
        if (!decodeURIComponent(location.href).includes(target)) return "";
        const rows = {};
        for (const row of document.querySelectorAll("[data-trip-index]")) {
            const index = row.getAttribute("data-trip-index"), text = row.innerText || "";
            if (!rows[index] || text.length > rows[index].length) rows[index] = text;
        }
        return JSON.stringify(Object.values(rows));
        """
        let deadline = Date().addingTimeInterval(25)
        while Date() < deadline {
            try await Task.sleep(for: .milliseconds(500))
            guard let output = try? await view.callAsyncJavaScript(script, arguments: ["target": target],
                                                                    in: nil, contentWorld: .page) as? String,
                  let rows = try? JSONDecoder().decode([String].self, from: Data(output.utf8)) else { continue }
            let estimates = rows.compactMap(Self.googleTrip)
            if !estimates.isEmpty { return estimates }
        }
        throw Failure.timeout
    }

    /// Radarbot routes with HERE: on 18 December 2026 its preview and HERE's router gave the same
    /// times, lengths and alternatives. HERE WeGo's web map asks that router with its public web
    /// key, so Rumbra reuses the key the page loads and asks for the same car route with traffic.
    func here(from start: CLLocationCoordinate2D, to end: CLLocationCoordinate2D) async throws -> [Estimate] {
        let view = web(.radarbot)
        if view.url?.host() != "wego.here.com" {
            view.load(URLRequest(url: URL(string: "https://wego.here.com/")!))
        }
        let key = """
        performance.getEntriesByType("resource").map(entry => {
            try { const query = new URL(entry.name).searchParams; return query.get("apikey") || query.get("apiKey"); }
            catch { return null; }
        }).find(Boolean)
        """
        try await wait(view, until: "return !!(\(key))")
        let script = """
        const query = new URLSearchParams({
            transportMode: "car", origin: `${fromLat},${fromLon}`, destination: `${toLat},${toLon}`,
            alternatives: "2", return: "summary,polyline", spans: "routeNumbers,length", units: "metric",
            apikey: \(key)
        });
        const response = await fetch("https://router.hereapi.com/v8/routes?" + query);
        return JSON.stringify({status: response.status, body: await response.text()});
        """
        let output = try await view.callAsyncJavaScript(script, arguments: [
            "fromLat": start.latitude, "fromLon": start.longitude, "toLat": end.latitude, "toLon": end.longitude
        ], in: nil, contentWorld: .page) as? String
        struct Reply: Decodable { let status: Int; let body: String }
        struct Routes: Decodable {
            struct Route: Decodable {
                struct Section: Decodable {
                    struct Summary: Decodable { let duration: Double; let length: Double }
                    struct Span: Decodable {
                        struct Number: Decodable { let value: String }
                        let length: Double?
                        let routeNumbers: [Number]?
                    }
                    let summary: Summary
                    let spans: [Span]?
                }
                let sections: [Section]
            }
            let routes: [Route]
        }
        let reply = try JSONDecoder().decode(Reply.self, from: Data((output ?? "").utf8))
        guard (200..<300).contains(reply.status) else { throw Failure.rejected(reply.status) }
        return try JSONDecoder().decode(Routes.self, from: Data(reply.body.utf8)).routes.map { route in
            var roads: [String: Double] = [:]
            for span in route.sections.flatMap({ $0.spans ?? [] }) {
                for number in span.routeNumbers ?? [] { roads[number.value, default: 0] += span.length ?? 0 }
            }
            let meters = route.sections.reduce(0) { $0 + $1.summary.length }
            return Estimate(seconds: route.sections.reduce(0) { $0 + $1.summary.duration }, meters: meters,
                            via: Self.mainRoads(roads, of: meters))
        }
    }

    /// Hidden behind the app's content but inside the window, so WebKit keeps running timers.
    private func web(_ provider: Provider) -> WKWebView {
        let view = views[provider] ?? {
            let configuration = WKWebViewConfiguration()
            configuration.websiteDataStore = .default()
            configuration.mediaTypesRequiringUserActionForPlayback = .all
            if provider == .radarbot {
                // WeGo asks for the location to centre its map; the route already carries the start.
                configuration.userContentController.addUserScript(WKUserScript(source: """
                navigator.geolocation.getCurrentPosition = (success, failure) => failure && failure({code: 1});
                navigator.geolocation.watchPosition = (success, failure) => { failure && failure({code: 1}); return 0; };
                """, injectionTime: .atDocumentStart, forMainFrameOnly: false))
            }
            let view = WKWebView(frame: CGRect(x: 0, y: 0, width: 1280, height: 900), configuration: configuration)
            view.customUserAgent = Self.agent
            view.isUserInteractionEnabled = false
            view.accessibilityElementsHidden = true
            return view
        }()
        views[provider] = view
        if view.window == nil {
            let windows = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.flatMap(\.windows)
            if let window = windows.first(where: \.isKeyWindow) ?? windows.first {
                window.insertSubview(view, at: 0)
                // A sheet shrinks the app's content and would reveal the planners behind it.
                if cover.superview !== window {
                    cover.frame = window.bounds
                    window.insertSubview(cover, aboveSubview: view)
                }
            }
        }
        return view
    }

    private let cover: UIView = {
        let cover = UIView()
        cover.backgroundColor = .black
        cover.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        cover.isUserInteractionEnabled = false
        return cover
    }()

    private func wait(_ view: WKWebView, until condition: String) async throws {
        let deadline = Date().addingTimeInterval(20)
        while Date() < deadline {
            if !view.isLoading, (try? await view.callAsyncJavaScript(condition, arguments: [:], in: nil,
                                                                      contentWorld: .page)) as? Bool == true { return }
            try await Task.sleep(for: .milliseconds(300))
        }
        throw Failure.timeout
    }

    /// The national road numbers that carry at least a third of the route, longest first. European
    /// E numbers only repeat them.
    private static func mainRoads(_ roads: [String: Double], of meters: Double) -> String? {
        let national = roads.filter { !$0.key.hasPrefix("E-") }
        let main = (national.isEmpty ? roads : national).filter { $0.value >= meters / 3 }
            .sorted { $0.value > $1.value }.prefix(2).map(\.key)
        return main.isEmpty ? nil : main.joined(separator: ", ")
    }

    private static func wazeName(_ name: String) -> String {
        // Waze appends a confidence score such as "AP-61 (8.6)".
        name.replacing(#/\s*\([0-9.]+\)/#, with: "").trimmingCharacters(in: .whitespaces)
    }

    /// Reads one trip row of the Spanish page, also in English. Google measures in the units of the
    /// route's country whatever the language: "59,7 millas" and "48 yd" in the UK, "1,1 km" in France.
    static func googleTrip(_ text: String) -> Estimate? {
        let lines = text.split(separator: "\n").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        var seconds: Double?
        var meters: Double?
        var via: String?
        for line in lines {
            let lower = line.lowercased()
            if seconds == nil, let match = lower.wholeMatch(of: #/(?:(\d+)\s*(?:h|hr|hrs|horas?))?\s*(?:(\d+)\s*min)?/#),
               match.1 != nil || match.2 != nil {
                seconds = Double((Int(match.1 ?? "0") ?? 0) * 3600 + (Int(match.2 ?? "0") ?? 0) * 60)
            } else if meters == nil, let match = lower.wholeMatch(of: #/([\d.,]+)\s*(km|m|millas?|miles?|mi|yd|ft|pies)/#) {
                var number = String(match.1)
                if number.contains(",") { number = number.replacing(".", with: "").replacing(",", with: ".") }
                else if number.wholeMatch(of: #/\d{1,3}(\.\d{3})+/#) != nil { number = number.replacing(".", with: "") }
                let scale: Double = switch match.2 {
                case "km": 1000
                case "m": 1
                case "yd": 0.9144
                case "ft", "pies": 0.3048
                default: 1609.344
                }
                meters = Double(number).map { $0 * scale }
            } else if via == nil, lower.hasPrefix("por ") || lower.hasPrefix("via ") || lower.hasPrefix("vía ") {
                // The page is in Spanish for every user: "A-6 y AP-61" reads "A-6, AP-61".
                via = String(line.drop { $0 != " " }.dropFirst()).replacing(" y ", with: ", ")
            }
        }
        guard let seconds, seconds > 0 else { return nil }
        return Estimate(seconds: seconds, meters: meters, via: via)
    }
}
