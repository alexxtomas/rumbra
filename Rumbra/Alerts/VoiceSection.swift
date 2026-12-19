import SwiftUI

/// Voice alerts, their language and the units of every distance and speed.
struct VoiceSection: View {
    @Environment(DriveSession.self) private var session
    @AppStorage("spoken") private var spoken = true
    @AppStorage(VoiceLanguage.key) private var language = VoiceLanguage.automatic
    @AppStorage(Units.key) private var units = Units.automatic

    var body: some View {
        Section {
            Toggle("Voice alerts", isOn: $spoken)
            Picker("Voice language", selection: $language) {
                ForEach(VoiceLanguage.allCases) { Text($0.title).tag($0) }
            }
            Picker("Units", selection: $units) {
                ForEach(Units.allCases) { Text($0.title).tag($0) }
            }
            Button { session.previewVoice() } label: { Label("Preview voice", systemImage: "speaker.wave.2.fill") }
        } footer: {
            Text("Alerts run while recording, also behind Waze, Google Maps or Radarbot. Radarbot may announce the same camera. A nearby camera may be on another road. Enhanced voices can be downloaded in Settings › Accessibility › Spoken Content.")
        }
    }
}
