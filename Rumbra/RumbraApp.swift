import SwiftUI
import MapKit

extension Color {
    static let pine = Color(red: 0.035, green: 0.37, blue: 0.31)
    static let mintRoute = Color(red: 0.46, green: 0.96, blue: 0.78)
    static let night = Color(red: 0.035, green: 0.14, blue: 0.18)
    static let paper = Color(uiColor: .secondarySystemGroupedBackground)
}

struct ActionStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.font(.headline).frame(maxWidth: .infinity)
            .padding(.vertical, 16).foregroundStyle(Color.white)
            .background(Color.pine.opacity(configuration.isPressed ? 0.8 : 1), in: .rect(cornerRadius: 18))
    }
}

@main
struct RumbraApp: App {
    @Environment(\.scenePhase) private var phase
    @State private var session = DriveSession()

    init() {
        // Every camera alert by voice and the DGT mobile stretches, also for earlier installs.
        let defaults = UserDefaults.standard
        if !defaults.bool(forKey: "alertsEverything") {
            defaults.set(true, forKey: "spoken")
            defaults.set(true, forKey: "zones")
            defaults.set(true, forKey: "alertsEverything")
        }
    }

    var body: some Scene {
        WindowGroup {
            TabView(selection: $session.selectedTab) {
                NavigationStack { Planner() }
                    .tabItem { Label("Drive", systemImage: "location.fill") }.tag(0)
                NavigationStack { HistoryView() }
                    .tabItem { Label("Trips", systemImage: "point.topleft.down.to.point.bottomright.curvepath.fill") }.tag(1)
                NavigationStack { AlertsView() }
                    .tabItem { Label("Alerts", systemImage: "dot.radiowaves.left.and.right") }.tag(2)
            }
            .environment(session)
            .onChange(of: phase, initial: true) { _, state in
                if state == .active { Task { await session.updateAnnouncements() } }
            }
            .onChange(of: DestinationRequest.shared.requestID, initial: true) { _, _ in
                if !DestinationRequest.shared.text.isEmpty { session.selectedTab = 0 }
            }
            .tint(Color(uiColor: UIColor { trait in
                trait.userInterfaceStyle == .dark ? UIColor(Color.mintRoute) : UIColor(Color.pine)
            }))
            .alert("Rumbra", isPresented: Binding(get: {
                session.notice != nil || session.journal.issue != nil
            }, set: { _ in session.notice = nil; session.journal.issue = nil })) {
                Button("OK") {}
            } message: { Text(LocalizedStringKey(session.notice ?? session.journal.issue ?? "")) }
            .alert("Allow precise location", isPresented: $session.needsPermission) {
                Button("Settings") { UIApplication.shared.open(URL(string: UIApplication.openSettingsURLString)!) }
                Button("Cancel", role: .cancel) {}
            } message: { Text("Allow location while using the app and turn on Precise Location to record a drive.") }
        }
    }
}

struct Metric: View {
    let title: LocalizedStringKey
    let value: String
    init(_ title: LocalizedStringKey, _ value: String) {
        self.title = title
        self.value = value
    }
    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(title).font(.caption).foregroundStyle(.secondary)
            Text(value).font(.system(.title3, design: .rounded, weight: .semibold)).monospacedDigit()
                .lineLimit(1).minimumScaleFactor(0.65)
        }.frame(maxWidth: .infinity, alignment: .leading)
    }
}
