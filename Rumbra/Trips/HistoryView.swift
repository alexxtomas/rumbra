import Charts
import SwiftUI
import MapKit

struct RecordingPanel: View {
    @Environment(DriveSession.self) private var session
    @AppStorage(Units.key) private var units = Units.automatic
    let drive: Drive
    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack {
                Image(systemName: "record.circle.fill").foregroundStyle(.red)
                Text(drive.destination.name).font(.headline).lineLimit(1)
                Spacer()
                Text(drive.departure, style: .timer).monospacedDigit().fixedSize()
            }
            HStack {
                Metric("Distance", units.distance(drive.meters))
                Metric("Speed", drive.samples.last?.speed.map(units.speed) ?? "—")
                Metric("Alerts", "\(drive.alerts)")
            }
            if session.drivePolicy == .off {
                Label {
                    if let country = session.driveCountry, country.policy == .off {
                        Text("Camera alerts are off in \(country.name) by law.")
                    } else { Text("Camera alerts are off near this border by law.") }
                } icon: { Image(systemName: "speaker.slash.fill") }
                    .font(.footnote).foregroundStyle(.secondary)
            }
            if let camera = session.nextCamera, let proximity = session.proximity {
                Label("\(camera.name) · \(units.distance(proximity))", systemImage: camera.kind.symbol)
                    .font(.headline).foregroundStyle(.orange)
            } else if session.dangerZone {
                Label("Danger zone", systemImage: "exclamationmark.triangle.fill")
                    .font(.headline).foregroundStyle(.orange)
            } else if let zone = session.zone {
                Label(zone.name, systemImage: "road.lanes").font(.headline).foregroundStyle(.orange)
            } else {
                TimelineView(.periodic(from: .now, by: 5)) { context in
                    Label(context.date.timeIntervalSince(session.lastUpdate) > 15 ? "Waiting for GPS" : "Recording on this iPhone",
                          systemImage: "location.fill").font(.footnote).foregroundStyle(.secondary)
                }
            }
            Button { session.finish() } label: { Label("End drive", systemImage: "stop.fill") }
                .buttonStyle(ActionStyle())
        }.padding(20)
    }
}

struct HistoryView: View {
    @Environment(DriveSession.self) private var session
    @AppStorage(Units.key) private var units = Units.automatic
    var body: some View {
        let drives = session.journal.drives
        List {
            if !drives.isEmpty {
                Section {
                    HStack {
                        Metric("Distance", units.distance(drives.reduce(0) { $0 + $1.meters }))
                        Metric("Time", timeText(drives.reduce(0) { $0 + $1.duration }))
                        Metric("Drives", "\(drives.count)")
                    }.padding(.vertical, 8)
                }
                if let accuracy = accuracy(drives) {
                    Section {
                        ForEach(accuracy, id: \.name) { item in
                            LabeledContent(item.name) {
                                Text("±\(timeText(item.error)) · \(item.count)").monospacedDigit()
                            }
                        }
                    } header: {
                        Text("Prediction accuracy")
                    } footer: {
                        Text("Average gap between each app's predicted time and the recorded drive, with the number of completed drives compared.")
                    }
                }
                Section("On this iPhone") {
                    ForEach(drives) { drive in
                        NavigationLink {
                            DriveDetail(drive: drive)
                        } label: {
                            VStack(alignment: .leading, spacing: 7) {
                                Text(drive.destination.name).font(.headline)
                                Text(drive.departure.formatted(date: .abbreviated, time: .shortened))
                                    .font(.caption).foregroundStyle(.secondary)
                                Text("\(units.distance(drive.meters)) · \(timeText(drive.duration)) · \(drive.navigator)")
                                    .font(.subheadline)
                            }.padding(.vertical, 6)
                        }
                    }.onDelete { offsets in
                        for i in offsets { session.journal.delete(drives[i]) }
                    }
                }
            }
        }
        .overlay {
            if drives.isEmpty {
                ContentUnavailableView("No trips yet", systemImage: "road.lanes",
                    description: Text("Completed drives and speed charts will appear here."))
            }
        }
        .navigationTitle("Trips")
        #if targetEnvironment(simulator) && DEBUG
        .toolbar {
            Button("Replay GPS") { session.replay() }.disabled(session.active != nil)
        }
        #endif
    }
}

private func accuracy(_ drives: [Drive]) -> [(name: String, error: Double, count: Int)]? {
    var gaps = [String: [Double]]()
    // Only drives that reached the destination say anything about a prediction.
    for drive in drives where drive.duration > 0 && (drive.samples.last.map {
        $0.location.distance(from: CLLocation(latitude: drive.destination.lat, longitude: drive.destination.lon)) < 300
    } ?? false) {
        for (name, seconds) in drive.predictions ?? [:] { gaps[name, default: []].append(abs(drive.duration - seconds)) }
    }
    let result = gaps.map { (name: $0.key, error: $0.value.reduce(0, +) / Double($0.value.count), count: $0.value.count) }
        .sorted { $0.error < $1.error }
    return result.isEmpty ? nil : result
}

struct DriveDetail: View {
    @AppStorage(Units.key) private var units = Units.automatic
    let drive: Drive
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                Map {
                    MapPolyline(coordinates: drive.samples.map(\.coordinate))
                        .stroke(Color.pine, style: .init(lineWidth: 5, lineCap: .round))
                    if let first = drive.samples.first { Marker("Start", coordinate: first.coordinate).tint(Color.pine) }
                    if let last = drive.samples.last { Marker("End", coordinate: last.coordinate).tint(.orange) }
                }.frame(height: 230).clipShape(.rect(cornerRadius: 22))
                HStack {
                    Metric("Start", drive.departure.formatted(date: .omitted, time: .shortened))
                    Metric("End", (drive.ended ?? drive.departure).formatted(date: .omitted, time: .shortened))
                    Metric("Duration", timeText(drive.duration))
                }
                HStack {
                    Metric("Distance", units.distance(drive.meters))
                    Metric("Average", units.speed(drive.average))
                    Metric("Peak", units.speed(drive.peak))
                }
                HStack {
                    Metric("Stopped", timeText(drive.stopped))
                    Metric("Alerts", "\(drive.alerts)")
                    Metric("Navigator", drive.navigator)
                }
                if let predictions = drive.predictions, !predictions.isEmpty {
                    Divider()
                    Text("Predicted vs. actual").font(.headline)
                    ForEach(predictions.sorted { abs($0.value - drive.duration) < abs($1.value - drive.duration) },
                            id: \.key) { name, seconds in
                        let delta = drive.duration - seconds
                        LabeledContent(name) {
                            Text("\(timeText(seconds)) · \(delta < 0 ? "−" : "+")\(timeText(abs(delta)))").monospacedDigit()
                        }
                    }
                    Text("Positive means the drive took longer than predicted. The closest prediction is first.")
                        .font(.caption).foregroundStyle(.secondary)
                } else if let estimate = drive.estimate {
                    let delta = drive.duration - estimate
                    LabeledContent("Apple estimate", value: timeText(estimate))
                    LabeledContent("Actual vs. estimate", value: (delta < 0 ? "−" : "+") + timeText(abs(delta)))
                }
                Divider()
                Text("Speed · \(units.speedUnit)").font(.headline)
                Chart(drive.samples, id: \.date) { sample in
                    if let speed = sample.speed.map(units.value) {
                        AreaMark(x: .value("Time", sample.date), y: .value("Speed", speed))
                            .foregroundStyle(.linearGradient(colors: [.teal.opacity(0.35), .teal.opacity(0.02)],
                                                             startPoint: .top, endPoint: .bottom))
                        LineMark(x: .value("Time", sample.date), y: .value("Speed", speed)).foregroundStyle(.teal)
                    }
                }.frame(height: 150)
            }.padding()
        }.navigationTitle(drive.destination.name).navigationBarTitleDisplayMode(.inline)
    }
}
