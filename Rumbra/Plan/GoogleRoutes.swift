import CoreLocation
import Security
import SwiftUI

enum GoogleRoutes {
    private static let keyQuery: [String: Any] = [
        kSecClass as String: kSecClassGenericPassword,
        kSecAttrService as String: "com.alexxtomas.rumbra.routes",
        kSecAttrAccount as String: "Google"
    ]

    static func key() -> String? {
        var query = keyQuery
        query[kSecReturnData as String] = true
        var result: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary, &result) == errSecSuccess,
              let data = result as? Data else { return nil }
        return String(data: data, encoding: .utf8)
    }

    static func configure(_ key: String?) -> Bool {
        guard let key else {
            let status = SecItemDelete(keyQuery as CFDictionary)
            return status == errSecSuccess || status == errSecItemNotFound
        }
        let attributes: [String: Any] = [
            kSecValueData as String: Data(key.utf8),
            kSecAttrAccessible as String: kSecAttrAccessibleWhenUnlockedThisDeviceOnly
        ]
        let entry = keyQuery.merging(attributes) { _, value in value }
        let status = SecItemAdd(entry as CFDictionary, nil)
        if status == errSecDuplicateItem {
            return SecItemUpdate(keyQuery as CFDictionary, attributes as CFDictionary) == errSecSuccess
        }
        return status == errSecSuccess
    }

    static func fastest(from start: CLLocationCoordinate2D, to end: CLLocationCoordinate2D, key: String) async throws -> Estimate {
        func point(_ coordinate: CLLocationCoordinate2D) -> [String: Any] {
            ["location": ["latLng": ["latitude": coordinate.latitude, "longitude": coordinate.longitude]]]
        }
        let url = URL(string: "https://routes.googleapis.com/directions/v2:computeRoutes")!
        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 12)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue(key, forHTTPHeaderField: "X-Goog-Api-Key")
        request.setValue(Bundle.main.bundleIdentifier, forHTTPHeaderField: "X-Ios-Bundle-Identifier")
        request.setValue("routes.duration,routes.distanceMeters", forHTTPHeaderField: "X-Goog-FieldMask")
        request.httpBody = try JSONSerialization.data(withJSONObject: [
            "origin": point(start), "destination": point(end), "travelMode": "DRIVE",
            "routingPreference": "TRAFFIC_AWARE_OPTIMAL", "computeAlternativeRoutes": true
        ])
        let session = URLSession(configuration: .ephemeral)
        defer { session.finishTasksAndInvalidate() }
        let (data, response) = try await session.data(for: request)
        guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw URLError(.badServerResponse) }
        struct Response: Decodable {
            struct Route: Decodable {
                let duration: String
                let distanceMeters: Double
            }
            let routes: [Route]
        }
        let routes = try JSONDecoder().decode(Response.self, from: data).routes
        let estimates = routes.compactMap { route -> Estimate? in
            guard route.duration.last == "s", let seconds = Double(route.duration.dropLast()) else { return nil }
            return Estimate(seconds: seconds, meters: route.distanceMeters)
        }
        guard let first = estimates.min(by: { $0.seconds < $1.seconds }) else { throw URLError(.cannotParseResponse) }
        return first
    }
}

struct RouteSettings: View {
    @Environment(\.dismiss) private var dismiss
    @State private var key = ""
    @State private var configured = GoogleRoutes.key() != nil
    @State private var failed = false
    @AppStorage("alerter") private var alerter = Navigator.companion("alerter", default: .radarbot)
    @AppStorage("guidance") private var guidance = Navigator.companion("guidance", default: .waze)
    @AppStorage("appleNavigation") private var appleNavigation = true
    var body: some View {
        NavigationStack {
            Form {
                Section {
                    LabeledContent("Apple Maps", value: String(localized: "MapKit"))
                    LabeledContent("Waze", value: String(localized: "Live map"))
                    LabeledContent("Google Maps", value: configured ? String(localized: "Routes API") : String(localized: "Website"))
                    LabeledContent("Radarbot", value: String(localized: "HERE router"))
                } header: {
                    Text("Route estimates")
                } footer: {
                    Text("Waze, Google and HERE are read from their public planners with live traffic. Radarbot routes with HERE, so HERE's time is Radarbot's. The apps can choose differently if you set avoid tolls or other preferences there. Each plan sends the start and destination coordinates to Waze, Google and HERE.")
                }
                Section {
                    Picker("Camera alerter", selection: $alerter) {
                        Text("Radarbot").tag(Navigator.radarbot.rawValue)
                        Text("None").tag("")
                    }
                    Picker("Guidance behind", selection: $guidance) {
                        Text("Waze").tag(Navigator.waze.rawValue)
                        Text("None").tag("")
                    }
                    Toggle("Navigate with Apple Maps", isOn: $appleNavigation)
                } header: {
                    Text("When you start")
                } footer: {
                    Text("Go with opens the app you chose in front. Before it, the Rumbra Ir shortcut opens the camera alerter and starts guidance behind to the same destination. Radarbot never opens as an alerter in a country whose law bans camera warnings. With both set to None, Go with needs no shortcut, except to hand Radarbot the destination as a GPX file when you drive with it. Turn on background alerts in Radarbot once. Turn off Apple Maps if its app is deleted: iOS does not tell Rumbra, and its time still appears for comparison.")
                }
                Section {
                    SecureField("Google Routes API key", text: $key)
                        .autocorrectionDisabled().textInputAutocapitalization(.never)
                    Button("Save on this iPhone") { save(key.trimmingCharacters(in: .whitespacesAndNewlines)) }
                        .disabled(key.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    if configured { Button("Disconnect", role: .destructive) { save(nil) } }
                    if failed { Text("Keychain unavailable. Please try again.").foregroundStyle(.red) }
                } footer: {
                    Text("Optional. Replaces the Google website with the official API. Each search sends your start and destination coordinates to Google. Charges may apply. Restrict the key to the Routes API and this iOS bundle.")
                }
                Section {
                    Text(Bundle.main.bundleIdentifier ?? "").font(.footnote.monospaced()).textSelection(.enabled)
                    Link("Google Maps terms", destination: URL(string: "https://maps.google.com/help/terms_maps/")!)
                    Link("Google privacy policy", destination: URL(string: "https://policies.google.com/privacy")!)
                }
            }.navigationTitle("Route settings").navigationBarTitleDisplayMode(.inline)
                .toolbar { Button("Done") { dismiss() } }
        }
    }

    private func save(_ value: String?) {
        guard GoogleRoutes.configure(value) else { failed = true; return }
        key = ""
        dismiss()
    }
}
