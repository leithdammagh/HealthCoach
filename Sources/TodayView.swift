import SwiftUI
import Charts

struct Sample: Identifiable {
    let id = UUID()
    let time: Date
    let value: Int
}

struct Ring: View {
    let value: Double
    let text: String
    let label: String
    let color: Color

    var body: some View {
        VStack(spacing: 8) {
            ZStack {
                Circle().stroke(color.opacity(0.18), lineWidth: 10)
                Circle().trim(from: 0, to: min(1, max(0.001, value)))
                    .stroke(color, style: StrokeStyle(lineWidth: 10, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                Text(text).font(.headline.bold()).minimumScaleFactor(0.5).lineLimit(1).padding(.horizontal, 10)
            }
            .frame(width: 96, height: 96)
            Text(label).font(.caption).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
    }
}

struct Metric: View {
    let symbol: String
    let title: String
    let value: String
    let detail: String

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Label(title, systemImage: symbol).font(.caption).foregroundStyle(.secondary)
            Text(value).font(.title2.bold())
            Text(detail).font(.caption2).foregroundStyle(.secondary).lineLimit(2)
        }
        .frame(maxWidth: .infinity, minHeight: 86, alignment: .leading)
        .padding(14)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 18))
    }
}

struct CalculatedBadge: View {
    var body: some View {
        Text("CALCULATED")
            .font(.caption2.weight(.bold))
            .padding(.horizontal, 6).padding(.vertical, 2)
            .background(.blue.opacity(0.2), in: Capsule())
            .foregroundStyle(.blue)
    }
}

struct TodayView: View {
    @EnvironmentObject var store: Store
    @EnvironmentObject var band: BandData
    @EnvironmentObject var ble: BLEManager
    @State private var showSettings = false

    private func samples(_ series: [(Date, Int)]) -> [Sample] { series.map { Sample(time: $0.0, value: $0.1) } }

    var body: some View {
        let now = Date()
        let drunk = store.hydrationMl(on: now)
        let goal = max(1, store.goalMl(on: now))
        let night = band.night(endingOn: now)
        let readiness = band.readiness(on: now)
        let steps = band.stepsTotal(on: now)
        let hr = band.hrSeries(on: now)
        let stress = band.stressSeries(on: now)

        NavigationStack {
            ScrollView {
                VStack(spacing: 16) {
                    if !band.hasData {
                        Card(title: "Bracelet", symbol: "dot.radiowaves.left.and.right") {
                            Text("No bracelet data yet. Open the Bracelet tab and connect your H59 to fill this dashboard.")
                                .foregroundStyle(.secondary)
                        }
                    } else {
                        // Rings: readiness, sleep, steps
                        VStack(spacing: 10) {
                            HStack {
                                Ring(value: Double(readiness?.score ?? 0) / 100,
                                     text: readiness.map { "\($0.score)%" } ?? "–",
                                     label: "Readiness", color: .green)
                                Ring(value: Double(night?.asleepMinutes ?? 0) / 480,
                                     text: night.map { hoursText($0.asleepMinutes) } ?? "–",
                                     label: "Sleep", color: .indigo)
                                Ring(value: Double(steps) / 10000,
                                     text: "\(steps)", label: "Steps", color: .orange)
                            }
                            if let r = readiness {
                                HStack { CalculatedBadge(); Spacer() }
                                ForEach(r.parts, id: \.self) { Text("• \($0)").font(.caption).foregroundStyle(.secondary).frame(maxWidth: .infinity, alignment: .leading) }
                            } else {
                                Text("Readiness needs last night's sleep plus 3 earlier days of heart-rate and HRV history. Days collected so far: \(band.baselineDays).")
                                    .font(.caption).foregroundStyle(.secondary)
                            }
                        }
                        .padding()
                        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 20))

                        // Metric tiles
                        LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 12) {
                            Metric(symbol: "heart.fill", title: "Heart rate",
                                   value: hr.last.map { "\($0.1) bpm" } ?? "–",
                                   detail: hr.last.map { "at \($0.0.timeText)" } ?? "no reading today")
                            Metric(symbol: "bed.double.fill", title: "Resting HR",
                                   value: band.restingHR(on: now).map { "\($0) bpm" } ?? "–",
                                   detail: "calculated from today's lowest readings")
                            Metric(symbol: "waveform.path.ecg", title: "HRV",
                                   value: band.averageHRV(on: now).map { "\($0) ms" } ?? "–",
                                   detail: "today's average")
                            Metric(symbol: "brain.head.profile", title: "Stress",
                                   value: stress.last.map { "\($0.1)" } ?? "–",
                                   detail: band.averageStress(on: now).map { "today's average \($0)" } ?? "no reading today")
                            Metric(symbol: "lungs.fill", title: "Blood oxygen",
                                   value: band.spo2Series(on: now).last.map { "\($0.1)%" } ?? "–",
                                   detail: band.spo2.isEmpty ? "needs your QWatch account (Bracelet tab)" : "latest hourly maximum")
                            Metric(symbol: "figure.walk", title: "Distance",
                                   value: String(format: "%.2f km", Double(band.distanceM(on: now)) / 1000),
                                   detail: "\(steps) steps today")
                        }

                        if let night {
                            Card(title: "Last night", symbol: "moon.stars.fill") {
                                Text("\(night.start.timeText) to \(night.end.timeText) · asleep \(hoursText(night.asleepMinutes)) · woke \(night.awakenings) times")
                                    .font(.subheadline)
                                Chart([2, 3, 4, 5], id: \.self) { stage in
                                    BarMark(x: .value("Minutes", night.minutes(stage: stage)),
                                            y: .value("Stage", SleepSegment(stage: stage, minutes: 0).name))
                                        .foregroundStyle(stage == 5 ? Color.orange : Color.indigo.opacity(stage == 3 ? 1 : stage == 4 ? 0.75 : 0.5))
                                        .annotation(position: .trailing) {
                                            Text(hoursText(night.minutes(stage: stage))).font(.caption2).foregroundStyle(.secondary)
                                        }
                                }
                                .chartXAxis(.hidden)
                                .frame(height: 150)
                                Text("Stages are the bracelet's own estimate from movement and heart rate.")
                                    .font(.caption).foregroundStyle(.secondary)
                            }
                        } else {
                            Card(title: "Sleep", symbol: "moon.stars.fill") {
                                Text(ble.account.isEmpty
                                     ? "Sleep stages need your QWatch Pro account name. Enter it in the Bracelet tab, then sync."
                                     : "No night ending today was found on the bracelet.")
                                    .font(.subheadline).foregroundStyle(.secondary)
                            }
                        }

                        if hr.count > 1 {
                            Card(title: "Heart rate today", symbol: "heart.fill") {
                                Chart(samples(hr)) { s in
                                    LineMark(x: .value("Time", s.time), y: .value("bpm", s.value))
                                        .interpolationMethod(.monotone)
                                        .foregroundStyle(.red)
                                }
                                .chartYScale(domain: .automatic(includesZero: false))
                                .frame(height: 150)
                                Text("Min \(hr.map { $0.1 }.min() ?? 0) · Max \(hr.map { $0.1 }.max() ?? 0) bpm, one reading every 5 minutes")
                                    .font(.caption).foregroundStyle(.secondary)
                            }
                        }

                        if stress.count > 1 {
                            Card(title: "Stress today", symbol: "brain.head.profile") {
                                Chart(samples(stress)) { s in
                                    BarMark(x: .value("Time", s.time, unit: .minute), y: .value("Stress", s.value), width: .fixed(6))
                                        .foregroundStyle(.teal)
                                }
                                .frame(height: 130)
                                Text("The bracelet derives stress from heart-rate variability. It is a wellness estimate, not a diagnosis.")
                                    .font(.caption).foregroundStyle(.secondary)
                            }
                        }
                    }

                    Card(title: "Hydration", symbol: "drop.fill") {
                        HStack {
                            VStack(alignment: .leading) {
                                Text("\(drunk) / \(goal) ml").font(.title3.bold())
                                ProgressView(value: min(1, Double(drunk) / Double(goal)))
                                Text("Logged by you, not measured by the bracelet").font(.caption).foregroundStyle(.secondary)
                            }
                        }
                        HStack {
                            ForEach([250, 330, 500], id: \.self) { ml in
                                Button("+\(ml) ml") { store.addDrink(kind: .water, ml: ml) }.buttonStyle(.borderedProminent)
                            }
                        }
                    }

                    Card(title: "Caffeine and creatine", symbol: "cup.and.saucer.fill") {
                        HStack {
                            VStack(alignment: .leading) {
                                Text("\(store.caffeineMg(on: now)) mg").font(.title3.bold())
                                Text("caffeine today").font(.caption).foregroundStyle(.secondary)
                            }
                            Spacer()
                            VStack(alignment: .trailing) {
                                HStack { Text("\(Int(store.caffeineActive(at: now))) mg").font(.title3.bold()); EstimateBadge() }
                                Text("still active").font(.caption).foregroundStyle(.secondary)
                            }
                        }
                        Divider()
                        HStack {
                            VStack(alignment: .leading) {
                                Text(store.creatineTaken(on: now) ? "Creatine taken" : "Creatine not taken").font(.subheadline.bold())
                                Text("Streak: \(store.creatineStreak) days").font(.caption).foregroundStyle(.secondary)
                            }
                            Spacer()
                            if store.creatineTaken(on: now) {
                                Button("Undo") { store.undoCreatine() }.buttonStyle(.bordered)
                            } else {
                                Button("Mark taken") { store.markCreatineTaken() }.buttonStyle(.borderedProminent)
                            }
                        }
                    }

                    Card(title: "Coach", symbol: "sparkles") {
                        let tips = band.tips(now: now, store: store) + store.tips(now: now)
                        if tips.isEmpty {
                            Text("Nothing to flag right now.").foregroundStyle(.secondary)
                        }
                        ForEach(tips) { tip in
                            HStack(alignment: .top, spacing: 12) {
                                Image(systemName: tip.symbol).frame(width: 24).foregroundStyle(.tint)
                                VStack(alignment: .leading, spacing: 4) {
                                    HStack { Text(tip.title).font(.subheadline.bold()); if tip.isEstimate { EstimateBadge() } }
                                    Text(tip.text).font(.subheadline).foregroundStyle(.secondary)
                                }
                            }
                        }
                    }

                    if let last = band.lastSync {
                        Text("Bracelet synced \(last.formatted(date: .abbreviated, time: .shortened))" + (band.battery.map { " · battery \($0)%" } ?? ""))
                            .font(.caption).foregroundStyle(.secondary)
                    }
                }
                .padding()
            }
            .navigationTitle("Today")
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    if ble.syncing { ProgressView() } else {
                        Button { ble.sync() } label: { Image(systemName: "arrow.triangle.2.circlepath") }.disabled(!ble.isBand)
                    }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button { showSettings = true } label: { Image(systemName: "gearshape") }
                }
            }
            .sheet(isPresented: $showSettings) { SettingsView() }
        }
    }
}
