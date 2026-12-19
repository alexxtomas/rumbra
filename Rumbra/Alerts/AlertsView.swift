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
                let live = index.cameras.filter { ($0.expires ?? .distantFuture) > Date() }
                let kinds = Dictionary(grouping: live, by: \.kind).mapValues(\.count)
                let loaded = live.reduce(into: [Country: Int]()) { $0[$1.country ?? .spain, default: 0] += 1 }
                Section {
                    NavigationLink { CameraMap(index: index) } label: {
                        Label("Explore map", systemImage: "map.fill")
                    }
                    ForEach(Camera.Kind.allCases, id: \.self) { kind in
                        KindToggle(kind: kind, count: kinds[kind] ?? 0)
                    }
                } header: { Text("Offline inventory") }
                  footer: {
                    Text("Counts cover every loaded country. Announced zones and trailer sites do not confirm a camera is operating.")
                }
                Section {
                    ForEach([Country.spain] + Country.allCases.filter { $0 != .spain }.sorted { $0.name < $1.name }) { country in
                        CountryRow(country: country, spain: index.generated, count: loaded[country])
                            .swipeActions {
                                if session.countries.stored[country] != nil {
                                    Button(role: .destructive) { session.countries.delete(country) } label: {
                                        Label("Delete", systemImage: "trash")
                                    }
                                }
                            }
                    }
                } header: { Text("Countries") }
                  footer: {
                    Text("Rumbra downloads the country you drive in or plan to, and refreshes files weekly. They come from Rumbra's public release, built from OpenStreetMap. Downloads send no location. Where the law limits alerts, Rumbra follows it.")
                }
                Section {
                    if let roads = session.geometry {
                        Toggle(isOn: $zones) {
                            Label {
                                Text("DGT surveillance stretches")
                                Text("\(roads.zones.count)").foregroundStyle(.secondary)
                            } icon: { Image(systemName: "road.lanes") }
                        }
                    }
                    Toggle("Refresh municipal schedules on open", isOn: $autoUpdate)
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
                } header: { Text("\(Country.spain.flag) Spain only") }
                  footer: {
                    Text("Municipal schedules come from Radares Anunciados, checked at most once every six hours on app open. No GPS data is sent.")
                }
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

struct CountryRow: View {
    @Environment(DriveSession.self) private var session
    let country: Country
    /// Spain's bundled snapshot date.
    let spain: String
    /// Alerts loaded for this country.
    let count: Int?

    var body: some View {
        let data = session.countries
        HStack(spacing: 12) {
            Text(country.flag).font(.title2).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 5) {
                    Text(country.name)
                    if session.country == country {
                        Image(systemName: "location.fill").font(.caption2).foregroundStyle(.tint)
                            .accessibilityLabel("You are here")
                    }
                }
                Text(LocalizedStringKey(country.policy.summary)).font(.caption)
                    .foregroundStyle(country.policy == .full ? Color.secondary : Color.orange)
                detail(data).font(.caption).foregroundStyle(.secondary)
            }
            Spacer(minLength: 8)
            if data.busy.contains(country) {
                ProgressView()
            } else if country.downloads && data.stored[country] == nil {
                Button { Task { await data.download(country) } } label: {
                    Image(systemName: data.problems[country] == nil ? "arrow.down.circle" : "arrow.clockwise.circle")
                        .font(.title2)
                }.buttonStyle(.borderless).accessibilityLabel("Download \(country.name)")
            }
        }
    }

    private func detail(_ data: CountryData) -> Text {
        if data.busy.contains(country) {
            return Text(data.stored[country] == nil ? "Downloading…" : "Updating…")
        }
        if let problem = data.problems[country], data.stored[country] == nil {
            return Text(LocalizedStringKey(problem)).foregroundStyle(.orange)
        }
        if country == .spain {
            return Text("Included · \(count ?? 0) alerts · \(Self.day(spain))")
        }
        if let stored = data.stored[country] {
            return Text("Downloaded · \(count ?? stored.cameras) alerts · \(Self.day(stored.generated))")
        }
        return country.downloads ? Text("Not downloaded") : Text("No camera data kept")
    }

    private static func day(_ stamp: String) -> String {
        (try? Date(stamp, strategy: .iso8601))?.formatted(date: .abbreviated, time: .omitted) ?? String(stamp.prefix(10))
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
    @State private var hidden = [Country]()
    @State private var banned: Country?
    @State private var camera: MapCameraPosition = .userLocation(fallback: .region(.madrid))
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
        .onAppear {
            if let current = session.current {
                camera = .region(MKCoordinateRegion(center: current.coordinate, latitudinalMeters: 6600, longitudinalMeters: 6600))
            }
        }
        .onMapCameraChange { context in
            let region = context.region
            let matches = index.cameras.filter { point in
                abs(point.lat - region.center.latitude) <= region.span.latitudeDelta / 2 &&
                abs(point.lon - region.center.longitude) <= region.span.longitudeDelta / 2 &&
                (point.expires ?? .distantFuture) > Date()
            }
            // Exact positions only where the law allows full alerts; see docs/countries.md.
            let shown = matches.filter { ($0.country?.policy ?? .full) == .full }
            hidden = Set(matches.compactMap(\.country).filter { $0.policy != .full }).sorted { $0.name < $1.name }
            banned = Country.containing(region.center).flatMap { $0.policy == .off ? $0 : nil }
            wide = shown.count > 180
            points = wide ? [] : shown
            visibleZones = wide ? [] : session.geometry?.zones.filter {
                $0.line.boundingMapRect.intersects(context.rect)
            } ?? []
        }
        .safeAreaInset(edge: .bottom) {
            VStack(spacing: 8) {
                if let banned {
                    Text("Rumbra keeps no camera data for \(banned.name), where camera alerts are off by law.")
                        .font(.footnote).multilineTextAlignment(.center)
                        .padding(12).background(.regularMaterial, in: .rect(cornerRadius: 16))
                } else if !hidden.isEmpty {
                    Text("Camera positions are hidden in \(hidden.map(\.name).formatted(.list(type: .and))), where the law allows only danger-zone warnings.")
                        .font(.footnote).multilineTextAlignment(.center)
                        .padding(12).background(.regularMaterial, in: .rect(cornerRadius: 16))
                }
                if let item = points.first(where: { $0.id == selected }) {
                    VStack(alignment: .leading) {
                        Text(item.name).font(.headline)
                        Text(item.source.uppercased()).font(.caption)
                    }.padding().background(.regularMaterial, in: .rect(cornerRadius: 16))
                } else if wide {
                    Text("Zoom in to see cameras").padding().background(.regularMaterial, in: Capsule())
                }
            }.padding()
        }
        .navigationTitle("Road alerts").navigationBarTitleDisplayMode(.inline)
    }
}
