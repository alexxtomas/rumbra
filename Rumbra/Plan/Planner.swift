@preconcurrency import MapKit
import SwiftUI

struct Planner: View {
    @Environment(DriveSession.self) private var session
    @State private var destination: Place?
    @State private var prefill = ""
    @State private var origin: Place?
    @State private var editing: Endpoint?
    @State private var routes: [MKRoute] = []
    @State private var reference: MKPolyline?
    @State private var problem: String?
    @State private var camera: MapCameraPosition = .region(.madrid)
    @State private var launching = false
    @State private var choice: Navigator?
    @State private var retry = 0
    @State private var usingLastFix = false
    @State private var settings = false
    private let board = RouteBoard.shared

    enum Endpoint: Int, Identifiable {
        case start, end
        var id: Int { rawValue }
    }
    private var start: CLLocationCoordinate2D? {
        if let origin { return origin.coordinate }
        guard let point = session.current, abs(point.timestamp.timeIntervalSinceNow) < 120 else { return nil }
        return point.coordinate
    }
    private var key: String {
        guard session.active == nil else { return "recording" }
        return "\(destination?.id ?? "")|\(origin?.id ?? (start == nil ? "pending" : "gps"))|\(retry)"
    }
    /// The tapped app, otherwise the fastest one that can be opened.
    private var navigator: Navigator {
        if let choice, choice.available { return choice }
        if let fastest = board.ranked.map(\.provider.navigator).first(where: \.available) { return fastest }
        return [Navigator.waze, .google, .apple, .radarbot].first { $0.available } ?? .local
    }

    var body: some View {
        VStack(spacing: 0) {
            ZStack(alignment: .top) {
                map
                if session.active == nil {
                    HStack {
                        Label("Rumbra", systemImage: "location.north.line.fill")
                            .font(.system(.title3, design: .rounded, weight: .heavy))
                            .foregroundStyle(Color.mintRoute)
                            .padding(.horizontal, 15).padding(.vertical, 10)
                            .background(Color.night, in: Capsule())
                        Spacer()
                        Button { settings = true } label: {
                            Image(systemName: "slider.horizontal.3").frame(width: 44, height: 44)
                                .background(.regularMaterial, in: Circle())
                        }.accessibilityLabel("Route settings")
                        Button {
                            origin = nil
                            session.locate()
                            camera = .userLocation(fallback: .automatic)
                            retry += 1
                        } label: {
                            Image(systemName: "location.fill").frame(width: 44, height: 44)
                                .background(.regularMaterial, in: Circle())
                        }.accessibilityLabel("Use current location")
                    }.padding()
                }
            }.frame(maxHeight: .infinity)
            if let active = session.active {
                RecordingPanel(drive: active)
            } else {
                VStack(alignment: .leading, spacing: 14) {
                    if let destination { plan(destination) }
                    else { home }
                }.padding(20).background(.background)
            }
        }
        .onChange(of: DestinationRequest.shared.requestID, initial: true) { _, _ in
            let request = DestinationRequest.shared
            guard !request.text.isEmpty else { return }
            defer { request.text = "" }
            guard session.active == nil else { return }
            // "Plan a drive to the office" goes straight to the comparison for a known place.
            if let known = session.journal.recents.first(where: {
                $0.name.compare(request.text, options: [.caseInsensitive, .diacriticInsensitive]) == .orderedSame
            }) {
                choose(known)
            } else {
                prefill = request.text
                editing = .end
            }
        }
        .sheet(item: $editing, onDismiss: { prefill = "" }) { field in
            FindPlace(field: field, initialQuery: prefill) { place in
                routes = []
                if field == .start { origin = place } else { choose(place) }
            }
        }
        .onChange(of: session.current?.timestamp) { _, _ in
            if usingLastFix, start != nil, destination != nil, session.active == nil {
                usingLastFix = false
                retry += 1
            }
        }
        .onChange(of: session.active?.id) { _, value in
            if value == nil { destination = nil; routes = []; origin = nil; reference = nil }
            else { camera = .userLocation(followsHeading: true, fallback: .automatic) }
        }
        .onChange(of: session.current != nil, initial: true) { _, located in
            if located && destination == nil && origin == nil { camera = .userLocation(fallback: .automatic) }
        }
        .onChange(of: destination) { _, _ in choice = nil }
        .sheet(isPresented: $settings, onDismiss: { retry += 1 }) { RouteSettings() }
        .task(id: key) { await compare() }
        .toolbar(.hidden, for: .navigationBar)
    }

    private func choose(_ place: Place) {
        destination = place
        if origin == nil { session.locate() }
        session.countries.prepare(Country.containing(place.coordinate))
    }

    private var map: some View {
        Map(position: $camera) {
            UserAnnotation()
            if let destination { Marker(destination.name, coordinate: destination.coordinate).tint(.orange) }
            if let origin { Marker(origin.name, coordinate: origin.coordinate).tint(Color.pine) }
            if let drive = session.active {
                if let reference {
                    MapPolyline(reference).stroke(Color.indigo.opacity(0.7), lineWidth: 6)
                }
                MapPolyline(coordinates: drive.samples.map(\.coordinate))
                    .stroke(Color.pine, style: .init(lineWidth: 6, lineCap: .round))
                if let camera = session.nextCamera {
                    Marker(camera.name, systemImage: camera.kind.symbol, coordinate: camera.coordinate).tint(.orange)
                }
            } else {
                ForEach(routes.indices.dropFirst(), id: \.self) { i in
                    MapPolyline(routes[i].polyline).stroke(.gray.opacity(0.7), lineWidth: 5)
                }
                if let fastest = routes.first {
                    MapPolyline(fastest.polyline).stroke(Color.pine, lineWidth: 6)
                }
            }
        }.mapStyle(.standard(elevation: .flat, pointsOfInterest: .excludingAll))
            .mapControls { MapCompass() }
    }

    @ViewBuilder private var home: some View {
        Text("Where to?").font(.system(.largeTitle, design: .rounded, weight: .bold))
        Button { editing = .end } label: {
            HStack {
                Image(systemName: "magnifyingglass").foregroundStyle(Color.mintRoute)
                Text("Search for a destination").fontWeight(.medium)
                Spacer()
                Image(systemName: "arrow.right")
            }.padding(18).foregroundStyle(.white).background(Color.night, in: .rect(cornerRadius: 18))
        }
        Button { editing = .start } label: {
            HStack {
                Label(origin?.name ?? String(localized: "Current location"), systemImage: "location.circle")
                    .lineLimit(1)
                Spacer()
                Text("Change").font(.subheadline)
            }
        }.buttonStyle(.borderless)
        if !session.journal.recents.isEmpty {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack {
                    ForEach(session.journal.recents) { place in
                        Button { choose(place) } label: {
                            Label(place.name, systemImage: "clock.arrow.circlepath")
                                .font(.subheadline.weight(.medium)).lineLimit(1)
                                .padding(12).background(.quaternary, in: Capsule())
                        }
                    }
                }
            }
        }
        if let index = session.index {
            let count = index.cameras.filter { ($0.expires ?? .distantFuture) > Date() }.count
            Label("\(count) offline alerts · \(index.coverage)", systemImage: "checkmark.shield.fill")
                .font(.footnote).foregroundStyle(.secondary)
        }
    }

    @ViewBuilder private func plan(_ place: Place) -> some View {
        HStack {
            Button { editing = .end } label: {
                Text(place.name).font(.title2.bold()).lineLimit(1).foregroundStyle(.primary)
            }.buttonStyle(.plain)
            Spacer()
            Button { destination = nil; routes = []; problem = nil } label: {
                Image(systemName: "xmark.circle.fill").font(.title2).foregroundStyle(.secondary)
            }.accessibilityLabel("Clear destination")
        }
        Button { editing = .start } label: {
            Label(origin?.name ?? String(localized: "Current location"), systemImage: "location.circle")
                .font(.subheadline).lineLimit(1)
        }
        if let problem {
            HStack {
                Text(LocalizedStringKey(problem)).font(.footnote).foregroundStyle(.secondary)
                Spacer()
                Button("Retry") { retry += 1; if origin == nil { session.locate() } }
            }
        } else {
            BoardView(board: board, selected: navigator.provider) { provider in
                switch board.status[provider] {
                case .failed?: retry += 1
                case .ready? where provider.navigator.available: choice = provider.navigator
                default: break
                }
            }
        }
        HStack(spacing: 10) {
            Button { begin(place) } label: {
                Label(navigator == .local ? String(localized: "Start recording")
                                          : String(localized: "Go with \(navigator.rawValue)"),
                      systemImage: "location.fill")
            }.buttonStyle(ActionStyle()).disabled(launching)
            Menu {
                ForEach(Navigator.allCases.filter(\.available)) { app in
                    Button(app == .local ? String(localized: "Record only") : app.rawValue) { choice = app }
                }
            } label: {
                Image(systemName: "ellipsis").font(.headline).frame(width: 54, height: 54)
                    .background(Color(uiColor: .secondarySystemBackground), in: .rect(cornerRadius: 18))
            }.accessibilityLabel("Navigate with")
        }
    }

    private func begin(_ place: Place) {
        launching = true
        let app = navigator
        reference = origin == nil ? routes.first?.polyline : nil
        let chosen = app.provider.flatMap { provider in board.ranked.first { $0.provider == provider } }
        let estimate = origin == nil ? (chosen ?? board.ranked.first)?.estimate.seconds : nil
        let predictions = origin == nil ? board.predictions : nil
        Task {
            await session.begin(place, estimate: estimate, predictions: predictions, navigator: app)
            launching = false
        }
    }

    private func compare() async {
        problem = nil
        routes = []
        guard let destination, session.active == nil else { board.clear(); return }
        guard let start else {
            board.clear()
            usingLastFix = true
            problem = "Waiting for GPS. You can also choose a starting point."
            return
        }
        board.begin(destination)
        async let web: Void = board.compare(from: start)
        await calculate(from: start, to: destination)
        await web
    }

    private func calculate(from start: CLLocationCoordinate2D, to destination: Place) async {
        let request = MKDirections.Request()
        request.source = MKMapItem(placemark: MKPlacemark(coordinate: start))
        request.destination = MKMapItem(placemark: MKPlacemark(coordinate: destination.coordinate))
        request.transportType = .automobile
        request.requestsAlternateRoutes = true
        let query = MKDirections(request: request)
        do {
            let response = try await withTaskCancellationHandler {
                try await query.calculate()
            } onCancel: { query.cancel() }
            guard !Task.isCancelled else { return }
            routes = response.routes.sorted { $0.expectedTravelTime < $1.expectedTravelTime }
            board.report(.apple, routes.first.map {
                Estimate(seconds: $0.expectedTravelTime, meters: $0.distance, via: $0.name)
            })
            if let first = routes.first { frame(first) }
        } catch {
            guard !Task.isCancelled else { return }
            board.report(.apple, nil)
        }
    }

    private func frame(_ route: MKRoute) {
        let rect = route.polyline.boundingMapRect
        camera = .rect(rect.insetBy(dx: -max(rect.width * 0.21, 500), dy: -max(rect.height * 0.35, 500)))
    }
}

struct BoardView: View {
    @AppStorage(Units.key) private var units = Units.automatic
    let board: RouteBoard
    let selected: Provider?
    let tap: (Provider) -> Void

    var body: some View {
        VStack(spacing: 6) {
            ForEach(board.ordered) { provider in
                Button { tap(provider) } label: { row(provider) }
                    .buttonStyle(.plain)
                    .accessibilityElement(children: .combine)
            }
        }
    }

    private func row(_ provider: Provider) -> some View {
        let status = board.status[provider] ?? .loading
        let winner = board.best == provider && board.ranked.count > 1
        return HStack(spacing: 12) {
            Image(systemName: provider.symbol).font(.subheadline.weight(.semibold))
                .frame(width: 32, height: 32)
                .background(winner ? Color.white.opacity(0.14) : Color.pine.opacity(0.12), in: Circle())
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text(provider.rawValue).font(.subheadline.weight(.semibold))
                    if winner {
                        Text("Fastest").font(.caption2.weight(.heavy))
                            .padding(.horizontal, 7).padding(.vertical, 2)
                            .background(Color.mintRoute, in: Capsule()).foregroundStyle(Color.night)
                    }
                }
                detail(provider, status).font(.caption).lineLimit(1)
                    .foregroundStyle(winner ? Color.white.opacity(0.75) : Color.secondary)
            }
            Spacer(minLength: 6)
            trailing(status, winner: winner)
        }
        .padding(.horizontal, 12).padding(.vertical, 8)
        .foregroundStyle(winner ? Color.white : Color.primary)
        .background(winner ? Color.night : Color(uiColor: .secondarySystemBackground), in: .rect(cornerRadius: 14))
        .overlay {
            if selected == provider {
                RoundedRectangle(cornerRadius: 14).strokeBorder(Color.mintRoute, lineWidth: 2)
            }
        }
        .contentShape(.rect(cornerRadius: 14))
    }

    private func detail(_ provider: Provider, _ status: RouteBoard.Status) -> Text {
        switch status {
        case .ready(let estimate):
            let missing = provider.navigator.available ? nil
                : provider == .apple ? String(localized: "Navigation off") : String(localized: "App not installed")
            return Text([missing, estimate.via, estimate.meters.map(units.distance)].compactMap { $0 }
                .joined(separator: " · "))
        case .loading:
            return Text("Checking traffic…")
        case .failed:
            return Text("Unavailable. Tap to retry.")
        }
    }

    @ViewBuilder private func trailing(_ status: RouteBoard.Status, winner: Bool) -> some View {
        switch status {
        case .ready(let estimate):
            VStack(alignment: .trailing, spacing: 1) {
                Text(timeText(estimate.seconds)).font(.system(.title3, design: .rounded, weight: .bold))
                    .monospacedDigit()
                if winner, let margin = board.margin, margin > 0 {
                    Text("−\(margin) min").font(.caption.weight(.bold)).foregroundStyle(Color.mintRoute)
                } else if !winner, let fastest = board.ranked.first?.estimate.seconds {
                    let behind = Int((estimate.seconds / 60).rounded()) - Int((fastest / 60).rounded())
                    if behind > 0 { Text("+\(behind) min").font(.caption).foregroundStyle(.secondary) }
                }
            }
        case .loading:
            ProgressView()
        case .failed:
            Image(systemName: "arrow.clockwise.circle.fill").font(.title2).foregroundStyle(Color.pine)
        }
    }
}

extension Navigator {
    var provider: Provider? {
        switch self {
        case .waze: .waze
        case .google: .google
        case .apple: .apple
        case .radarbot: .radarbot
        case .local: nil
        }
    }
}

extension MKCoordinateRegion {
    static let madrid = Self(center: .init(latitude: 40.421, longitude: -3.70),
                              latitudinalMeters: 6600, longitudinalMeters: 6600)
}

struct FindPlace: View {
    @Environment(\.dismiss) private var dismiss
    let field: Planner.Endpoint
    let choose: (Place) -> Void
    init(field: Planner.Endpoint, initialQuery: String, choose: @escaping (Place) -> Void) {
        self.field = field
        self.choose = choose
        _query = State(initialValue: initialQuery)
    }
    @State private var query = ""
    @State private var results = [Place]()
    @State private var searching = false
    @State private var failure = false
    @FocusState private var focused: Bool
    var body: some View {
        NavigationStack {
            List {
                TextField("Address or place", text: $query).focused($focused)
                    .autocorrectionDisabled().submitLabel(.search)
                if searching { ProgressView() }
                if failure { Text("Search unavailable. Try again.") }
                if !searching && results.isEmpty && !failure && query.count > 2 {
                    Text("No results for this place.")
                }
                ForEach(results) { result in
                    Button { choose(result); dismiss() } label: {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(result.name).bold()
                            Text(result.detail).font(.footnote).foregroundStyle(.secondary)
                        }
                    }
                }
            }
            .navigationTitle(field == .end ? "Destination" : "Starting point")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { Button("Cancel") { dismiss() } }
            .onAppear { focused = true }
            .task(id: query) { await search() }
        }
    }

    private func search() async {
        results = []; failure = false; searching = false
        let text = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard text.count > 2 else { return }
        searching = true
        do {
            try await Task.sleep(for: .milliseconds(350))
            let request = MKLocalSearch.Request()
            request.naturalLanguageQuery = text
            request.region = MKCoordinateRegion(center: .init(latitude: 40.25, longitude: -3.5),
                                                latitudinalMeters: 1_100_000, longitudinalMeters: 1_100_000)
            let response = try await MKLocalSearch(request: request).start()
            guard !Task.isCancelled else { return }
            var seen = Set<String>()
            results = response.mapItems.compactMap { item in
                let coordinate = item.placemark.coordinate
                let result = Place(name: item.name ?? text, detail: item.placemark.title ?? "",
                                   lat: coordinate.latitude, lon: coordinate.longitude)
                return seen.insert(result.id).inserted ? result : nil
            }
        } catch {
            guard !Task.isCancelled else { return }
            failure = true
        }
        searching = false
    }
}
