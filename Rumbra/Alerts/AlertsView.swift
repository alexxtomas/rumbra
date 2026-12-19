import SwiftUI
import MapKit

struct AlertsView: View {
    @Environment(DriveSession.self) private var session
    @AppStorage("autoUpdate") private var autoUpdate = false
    @AppStorage("spoken") private var spoken = true
    @AppStorage("zones") private var zones = true
    var body: some View {
        List {
            Section {
                Toggle("Spanish voice alerts", isOn: $spoken)
                Button { session.previewVoice() } label: { Label("Preview voice", systemImage: "speaker.wave.2.fill") }
            } footer: {
                Text("Alerts run while recording, also behind Waze, Google Maps or Radarbot. Radarbot may announce the same camera. A nearby camera may be on another road.")
            }
            if let index = session.index {
                Section {
                    NavigationLink { CameraMap(index: index) } label: {
                        Label("Explore Spain", systemImage: "map.fill")
                    }
                    ForEach(Camera.Kind.allCases, id: \.self) { kind in
                        KindToggle(kind: kind, count: index.cameras.filter {
                            $0.kind == kind && ($0.expires ?? .distantFuture) > Date()
                        }.count)
                    }
                    if let roads = session.geometry {
                        Toggle(isOn: $zones) {
                            Label {
                                Text("DGT surveillance stretches")
                                Text("\(roads.zones.count)").foregroundStyle(.secondary)
                            } icon: { Image(systemName: "road.lanes") }
                        }
                    }
                } header: { Text("Offline inventory") }
                  footer: {
                    Text("Updated \(String(index.generated.prefix(10))). Announced zones and trailer sites do not confirm a camera is operating.")
                }
                Section {
                    Toggle("Refresh when opening Rumbra", isOn: $autoUpdate)
                        .onChange(of: autoUpdate) { _, enabled in
                            if enabled { Task { await session.updateAnnouncements() } }
                        }
                    Button {
                        Task { await session.updateAnnouncements(force: true) }
                    } label: {
                        if session.refreshing { ProgressView() }
                        else { Label("Update announced zones", systemImage: "arrow.clockwise") }
                    }.disabled(session.refreshing)
                    if session.refreshFailed { Text("Update failed. Previous data retained.").foregroundStyle(.orange) }
                    if let checked = session.lastRefresh {
                        LabeledContent("Last check", value: checked.formatted(date: .abbreviated, time: .shortened))
                    }
                } header: { Text("Municipal schedules") }
                  footer: { Text("Checks Radares Anunciados at most once every six hours on app open. No GPS data is sent.") }
                Section("Data credits") {
                    Link("Radares Anunciados, © OpenStreetMap contributors and the sources listed below",
                         destination: URL(string: "https://geiserx.github.io/radares-anunciados-ha/")!)
                    Link("Open Database License 1.0", destination: URL(string: "https://opendatacommons.org/licenses/odbl/1-0/")!)
                    ForEach(index.sources) { source in
                        if let url = URL(string: source.url) {
                            Link(source.credit, destination: url)
                        } else { Text(source.credit) }
                    }
                }.font(.footnote)
            } else { Text(session.indexError ?? "Offline data unavailable") }
        }.navigationTitle("Alerts")
    }
}

struct KindToggle: View {
    let kind: Camera.Kind
    let count: Int
    @AppStorage private var enabled: Bool
    init(kind: Camera.Kind, count: Int) {
        self.kind = kind
        self.count = count
        _enabled = AppStorage(wrappedValue: true, kind.rawValue)
    }

    var body: some View {
        Toggle(isOn: $enabled) {
            Label {
                Text(LocalizedStringKey(kind.title))
                Text("\(count)").foregroundStyle(.secondary)
            } icon: { Image(systemName: kind.symbol) }
        }
    }
}

struct CameraMap: View {
    @Environment(DriveSession.self) private var session
    @State private var visibleZones = [RoadGeometry.Zone]()
    let index: CameraIndex
    @State private var points = [Camera]()
    @State private var selected: String?
    @State private var wide = false
    @State private var camera: MapCameraPosition = .region(.madrid)
    var body: some View {
        Map(position: $camera, selection: $selected) {
            UserAnnotation()
            ForEach(visibleZones) { zone in
                MapPolyline(zone.line).stroke(Color.orange.opacity(0.65), lineWidth: 4)
            }
            ForEach(points) { point in
                Marker(point.name, systemImage: point.kind.symbol, coordinate: point.coordinate)
                    .tint(point.kind == .light ? Color.orange : Color.pine).tag(point.id)
            }
        }
        .mapControls { MapCompass(); MapUserLocationButton() }
        .onMapCameraChange { context in
            let region = context.region
            let matches = index.cameras.filter { point in
                abs(point.lat - region.center.latitude) <= region.span.latitudeDelta / 2 &&
                abs(point.lon - region.center.longitude) <= region.span.longitudeDelta / 2 &&
                (point.expires ?? .distantFuture) > Date()
            }
            wide = matches.count > 180
            points = wide ? [] : matches
            visibleZones = wide ? [] : session.geometry?.zones.filter {
                $0.line.boundingMapRect.intersects(context.rect)
            } ?? []
        }
        .safeAreaInset(edge: .bottom) {
            if let item = points.first(where: { $0.id == selected }) {
                VStack(alignment: .leading) {
                    Text(item.name).font(.headline)
                    Text(item.source.uppercased()).font(.caption)
                }.padding().background(.regularMaterial, in: .rect(cornerRadius: 16)).padding()
            } else if wide {
                Text("Zoom in to see cameras").padding().background(.regularMaterial, in: Capsule())
            }
        }
        .navigationTitle("Road alerts").navigationBarTitleDisplayMode(.inline)
    }
}
