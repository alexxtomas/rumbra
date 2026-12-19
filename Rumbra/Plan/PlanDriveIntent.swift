import AppIntents
import Foundation

@MainActor @Observable
final class DestinationRequest {
    static let shared = DestinationRequest()
    var text = ""
    var requestID = UUID()

    func search(for destination: String) {
        text = destination
        requestID = UUID()
    }
}

struct PlanDriveIntent: AppIntent {
    static var title: LocalizedStringResource = "Plan a drive"
    static var openAppWhenRun = true

    @Parameter(title: "Destination", requestValueDialog: "Where do you want to go?")
    var destination: String

    @MainActor
    func perform() async throws -> some IntentResult {
        DestinationRequest.shared.search(for: destination)
        return .result()
    }
}

struct RumbraShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(intent: PlanDriveIntent(),
                    phrases: ["Plan a drive with \(.applicationName)"],
                    shortTitle: "Plan a drive", systemImageName: "location.fill")
    }
}
