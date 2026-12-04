import SwiftUI
import Charts
import MapKit

// MARK: - Shared pieces

struct Advice: View {
    let items: [String]
    var body: some View {
        if !items.isEmpty {
            Section {
                ForEach(items, id: \.self) { item in
                    Label(item, systemImage: "lightbulb.fill").font(.subheadline)
                }
            } header: { Text("Recommendations") }
        }
    }
}

struct TrendChart: View {
    let data: [DayTotal]
    let color: Color
    var body: some View {
        Chart(data) { item in
            BarMark(x: .value("Day", item.day, unit: .day), y: .value("Value", item.value))
                .foregroundStyle(color)
        }
        .frame(height: 140)
    }
}

struct SeriesChart: View {
    let data: [Sample]
    let color: Color
    var bars = false
    var body: some View {
        Chart(data) { s in
            if bars {
                BarMark(x: .value("Time", s.time, unit: .minute), y: .value("Value", s.value), width: .fixed(6))
                    .foregroundStyle(color)
            } else {
                LineMark(x: .value("Time", s.time), y: .value("Value", s.value))
                    .interpolationMethod(.monotone)
                    .foregroundStyle(color)
            }
        }
        .chartYScale(domain: .automatic(includesZero: false))
        .frame(height: 170)
    }
}

extension BandData {
    func week(_ metric: (Date) -> Int?) -> [DayTotal] {
        (0..<7).reversed().map { offset in
            let day = Date().addingDays(-offset).dayStart
            return DayTotal(day: day, value: metric(day) ?? 0)
        }
    }

    func samples(_ series: [(Date, Int)]) -> [Sample] { series.map { Sample(time: $0.0, value: $0.1) } }
}

struct DayPicker: View {
    @Binding var day: Date
    var body: some View {
        HStack {
            Button { day = day.addingDays(-1) } label: { Image(systemName: "chevron.left") }
                .buttonStyle(.borderless)
            Spacer()
            Text(day.isSameDay(Date()) ? "Today" : day.formatted(date: .abbreviated, time: .omitted)).font(.headline)
            Spacer()
            Button { day = day.addingDays(1) } label: { Image(systemName: "chevron.right") }
                .buttonStyle(.borderless)
                .disabled(day.isSameDay(Date()))
        }
    }
}

// MARK: - Sleep

struct StageSpan: Identifiable {
    let id = UUID()
    let start: Date
    let end: Date
    let name: String
    let stage: Int
}

struct SleepDetailView: View {
    @EnvironmentObject var band: BandData
    @EnvironmentObject var store: Store
    @State private var index = 0

    private var nights: [SleepNight] { band.nights.reversed() }

    private func spans(_ night: SleepNight) -> [StageSpan] {
        var t = night.start
        return night.segments.map { seg in
            let end = t.addingTimeInterval(Double(seg.minutes) * 60)
            defer { t = end }
            return StageSpan(start: t, end: end, name: seg.name, stage: seg.stage)
        }
    }

    private func color(_ stage: Int) -> Color {
        switch stage {
        case 3: return .indigo
        case 4: return .purple
        case 5: return .orange
        default: return .blue.opacity(0.6)
        }
    }

    private func percent(_ part: Int, _ whole: Int) -> String { whole > 0 ? "\(part * 100 / whole)%" : "–" }

    private func advice(_ n: SleepNight) -> [String] {
        var out: [String] = []
        let asleep = n.asleepMinutes
        if asleep < 420 { out.append("You slept \(hoursText(asleep)). Most adults do best on 7 to 9 hours; an earlier bedtime tonight closes the gap.") }
        if n.inBedMinutes > 0, asleep * 100 / n.inBedMinutes < 85 { out.append("You were awake for \(hoursText(n.minutes(stage: 5))) of the night. A cooler, darker room and no screens in the last 30 minutes usually help.") }
        if asleep > 0, n.minutes(stage: 3) * 100 / asleep < 13 { out.append("Deep sleep was \(percent(n.minutes(stage: 3), asleep)) of the night, below the typical 13 to 23%. Alcohol and late heavy training are common causes.") }
        if asleep > 0, n.minutes(stage: 4) * 100 / asleep < 18 { out.append("REM was \(percent(n.minutes(stage: 4), asleep)), below the typical 20 to 25%. REM comes mostly in the last hours, so cutting sleep short costs it first.") }
        let late = store.drinks(on: n.start.addingTimeInterval(-6 * 3600)).filter { $0.caffeineMg > 0 && n.start.timeIntervalSince($0.date) < 8 * 3600 && $0.date < n.start }
        if !late.isEmpty { out.append("You logged caffeine within 8 hours of falling asleep that night. Compare with nights when you stopped earlier.") }
        if out.isEmpty { out.append("Duration and stage balance are in the typical range. Keeping the same bedtime is the most useful habit to protect it.") }
        return out
    }

    var body: some View {
        List {
            if nights.isEmpty {
                Text("No sleep has been downloaded yet. Enter your QWatch Pro account in the Bracelet tab, then sync.")
                    .foregroundStyle(.secondary)
                NapSection()
            } else {
                let n = nights[min(index, nights.count - 1)]
                let hr = band.hr.filter { Double($0.key) >= n.start.timeIntervalSince1970 && Double($0.key) <= n.end.timeIntervalSince1970 }.map { $0.value }
                let hrv = band.hrv.filter { Double($0.key) >= n.start.timeIntervalSince1970 && Double($0.key) <= n.end.timeIntervalSince1970 }.map { $0.value }

                Section {
                    Picker("Night", selection: $index) {
                        ForEach(Array(nights.enumerated()), id: \.offset) { i, night in
                            Text(night.end.formatted(date: .abbreviated, time: .omitted)).tag(i)
                        }
                    }
                    VStack(alignment: .leading, spacing: 4) {
                        Text(hoursText(n.asleepMinutes)).font(.system(size: 44, weight: .bold, design: .rounded))
                        Text("asleep, \(n.start.timeText) to \(n.end.timeText)").foregroundStyle(.secondary)
                    }
                    Chart(spans(n)) { span in
                        BarMark(xStart: .value("Start", span.start), xEnd: .value("End", span.end), y: .value("Stage", span.name))
                            .foregroundStyle(color(span.stage))
                    }
                    .chartYScale(domain: ["Awake", "REM", "Light", "Deep"])
                    .frame(height: 170)
                } header: { Text("Night") } footer: {
                    Text("Stages are the bracelet's estimate from movement and heart rate, not a lab measurement.")
                }

                let a = SleepAnalysis(night: n, band: band, store: store)
                Section {
                    HStack {
                        Spacer()
                        Ring(value: Double(a.score) / 100, text: "\(a.score)", label: "Sleep score", size: 120, line: 12)
                        Spacer()
                    }
                    LabeledContent("Performance", value: "\(a.performance)%  ·  \(hoursText(n.asleepMinutes)) of 8h")
                    LabeledContent("Efficiency", value: "\(a.efficiency)% of time in bed asleep")
                    LabeledContent("Restorative sleep", value: "\(a.restorative)% deep + REM")
                    LabeledContent("Consistency", value: a.consistency.map { "\($0)%  ·  bedtime varies ±\(a.bedtimeSpreadMin ?? 0) min" } ?? "needs 3 nights")
                    LabeledContent("Sleep debt, 7 nights", value: hoursText(a.debtMin))
                } header: { HStack { Text("Analysis"); CalculatedBadge() } } footer: {
                    Text("Score: half duration, then efficiency, restorative share and bedtime regularity. Typical targets are 85% efficiency or more and 40 to 50% restorative sleep.")
                }

                Section {
                    LabeledContent("Sleep needed", value: hoursText(a.needTonightMin))
                    ForEach(a.needParts, id: \.self) { Text($0).font(.caption).foregroundStyle(.secondary) }
                    LabeledContent("In bed by", value: a.bedtimeTonight.timeText)
                } header: { Text("Tonight") } footer: {
                    Text("Worked back from your wake-up time in Settings, with 15 minutes to fall asleep.")
                }

                Section {
                    LabeledContent("Deep", value: "\(hoursText(n.minutes(stage: 3)))  ·  \(percent(n.minutes(stage: 3), n.asleepMinutes))")
                    LabeledContent("REM", value: "\(hoursText(n.minutes(stage: 4)))  ·  \(percent(n.minutes(stage: 4), n.asleepMinutes))")
                    LabeledContent("Light", value: "\(hoursText(n.minutes(stage: 2)))  ·  \(percent(n.minutes(stage: 2), n.asleepMinutes))")
                    LabeledContent("Awake", value: "\(hoursText(n.minutes(stage: 5)))  ·  \(n.awakenings) times")
                    LabeledContent("Time in bed", value: hoursText(n.inBedMinutes))
                    LabeledContent("Sleep efficiency", value: percent(n.asleepMinutes, n.inBedMinutes))
                } header: { Text("Breakdown") }

                Section {
                    LabeledContent("Lowest heart rate", value: hr.min().map { "\($0) bpm" } ?? "–")
                    LabeledContent("Average heart rate", value: hr.isEmpty ? "–" : "\(hr.reduce(0, +) / hr.count) bpm")
                    LabeledContent("Average HRV", value: hrv.isEmpty ? "–" : "\(hrv.reduce(0, +) / hrv.count) ms")
                } header: { Text("During the night") }

                NapSection()

                Section {
                    TrendChart(data: band.week { day in band.night(endingOn: day).map { $0.asleepMinutes } }, color: .indigo)
                    Text("Minutes asleep per night, last 7 days.").font(.caption).foregroundStyle(.secondary)
                } header: { Text("Trend") }

                Advice(items: advice(n))
            }
        }
        .navigationTitle("Sleep")
    }
}

struct NapSection: View {
    @EnvironmentObject var band: BandData
    @EnvironmentObject var store: Store

    private func summary(_ nap: Nap) -> String {
        guard let end = nap.end else { return "in progress" }
        let hr = band.averageHR(from: nap.start, to: end).map { "  ·  avg \($0) bpm" } ?? ""
        return "\(nap.start.timeText) to \(end.timeText)  ·  \(nap.minutes) min\(hr)"
    }

    var body: some View {
        let today = Date()
        let logged = store.naps(on: today)
        let possible = band.possibleNaps(on: today).filter { p in
            !logged.contains { $0.start < p.1 && ($0.end ?? Date()) > p.0 }
        }
        Section {
            if let nap = store.activeNap {
                LabeledContent("Napping since", value: nap.start.timeText)
                Button("I'm awake: end nap") { store.endNap() }.tint(Color.orange)
            } else {
                Menu("I'm going to nap") {
                    Button("20 minutes (power nap)") { store.startNap(plannedMin: 20) }
                    Button("30 minutes") { store.startNap(plannedMin: 30) }
                    Button("90 minutes (full cycle)") { store.startNap(plannedMin: 90) }
                    Button("No alarm") { store.startNap(plannedMin: 0) }
                }
            }
            ForEach(logged.filter { $0.end != nil }) { nap in
                LabeledContent(nap.detected ? "Nap (detected)" : "Nap", value: summary(nap))
                    .swipeActions { Button("Delete", role: .destructive) { store.removeNap(nap.id) } }
            }
            ForEach(Array(possible.enumerated()), id: \.offset) { _, p in
                HStack {
                    VStack(alignment: .leading) {
                        HStack { Text("Possible nap"); EstimateBadge() }
                        Text("\(p.0.timeText) to \(p.1.timeText)").font(.caption).foregroundStyle(.secondary)
                    }
                    Spacer()
                    Button("Confirm") { store.addNap(start: p.0, end: p.1, detected: true) }.buttonStyle(.bordered)
                }
            }
        } header: { Text("Naps today") } footer: {
            Text("A timed nap sends an alert when it is up. Possible naps are detected after a sync from stretches of 30 minutes or more with no steps and a heart rate near your resting level. Sitting very still looks the same, so confirm them yourself. Confirmed naps reduce tonight's sleep need.")
        }
    }
}

// MARK: - Heart rate

struct HeartDetailView: View {
    @EnvironmentObject var band: BandData
    @EnvironmentObject var store: Store
    @EnvironmentObject var ble: BLEManager
    @State private var day = Date()

    private func zones(_ values: [Int]) -> [(String, Int)] {
        guard store.settings.age > 0 else { return [] }
        let maxHR = Double(220 - store.settings.age)
        let names = ["Rest (under 50%)", "Zone 1 (50 to 60%)", "Zone 2 (60 to 70%)", "Zone 3 (70 to 80%)", "Zone 4 (80 to 90%)", "Zone 5 (over 90%)"]
        var counts = [Int](repeating: 0, count: 6)
        for v in values {
            let r = Double(v) / maxHR
            counts[r < 0.5 ? 0 : r < 0.6 ? 1 : r < 0.7 ? 2 : r < 0.8 ? 3 : r < 0.9 ? 4 : 5] += 5
        }
        return Array(zip(names, counts))
    }

    private var advice: [String] {
        var out: [String] = []
        if let rhr = band.restingHR(on: day), let base = band.baseline(before: day, band.restingHR) {
            let diff = Double(rhr) - base.value
            if diff > 5 { out.append("Resting heart rate is \(Int(diff)) bpm above your \(base.days)-day average. Go easier, hydrate, and prioritise sleep tonight.") }
            else if diff < -3 { out.append("Resting heart rate is below your average, a common sign of good recovery.") }
            else { out.append("Resting heart rate is in line with your \(base.days)-day average.") }
        } else {
            out.append("A personal resting baseline appears after 3 days of data.")
        }
        if store.settings.age == 0 { out.append("Add your age in the profile to see time in heart-rate zones.") }
        return out
    }

    var body: some View {
        let series = band.hrSeries(on: day)
        let values = series.map { $0.1 }
        List {
            Section {
                DayPicker(day: $day)
                if series.count > 1 {
                    SeriesChart(data: band.samples(series), color: .red)
                } else {
                    Text("No heart-rate readings for this day.").foregroundStyle(.secondary)
                }
            } footer: { Text("One reading every 5 minutes, recorded by the bracelet.") }

            Section {
                LabeledContent("Lowest", value: values.min().map { "\($0) bpm" } ?? "–")
                LabeledContent("Average", value: values.isEmpty ? "–" : "\(values.reduce(0, +) / values.count) bpm")
                LabeledContent("Highest", value: values.max().map { "\($0) bpm" } ?? "–")
                LabeledContent("Resting (calculated)", value: band.restingHR(on: day).map { "\($0) bpm" } ?? "–")
                LabeledContent("Readings", value: "\(values.count)")
            } header: { Text("Summary") } footer: {
                Text("Resting heart rate is calculated as the average of the lowest 10% of the day's readings.")
            }

            let z = zones(values)
            if !z.isEmpty {
                Section {
                    ForEach(z, id: \.0) { name, minutes in
                        LabeledContent(name, value: "\(minutes) min")
                    }
                } header: { HStack { Text("Time in zones"); EstimateBadge() } } footer: {
                    Text("Zones use an estimated maximum of 220 minus your age (\(220 - store.settings.age) bpm). Each 5-minute reading counts as 5 minutes.")
                }
            }

            Section {
                Button(ble.measuring ? "Measuring, keep still…" : "Measure now") { ble.measureHeartRate() }
                    .disabled(!ble.isBand || ble.measuring || ble.syncing)
                if let bpm = ble.liveHR { LabeledContent("Live reading", value: "\(bpm) bpm") }
            } header: { Text("On demand") }

            Section {
                TrendChart(data: band.week(band.restingHR), color: .red)
                Text("Resting heart rate, last 7 days.").font(.caption).foregroundStyle(.secondary)
            } header: { Text("Trend") }

            Advice(items: advice)
        }
        .navigationTitle("Heart rate")
    }
}

// MARK: - Stress, HRV, SpO2

struct StressDetailView: View {
    @EnvironmentObject var band: BandData
    @EnvironmentObject var store: Store
    @State private var day = Date()

    private func advice(_ series: [(Date, Int)]) -> [String] {
        var out: [String] = []
        guard let peak = series.max(by: { $0.1 < $1.1 }) else { return ["No stress readings for this day yet."] }
        out.append("Your highest reading was \(peak.1) at \(peak.0.timeText). Note what you were doing then; patterns show up within a week or two.")
        if let avg = band.averageStress(on: day), let base = band.baseline(before: day, band.averageStress) {
            if Double(avg) > base.value + 10 { out.append("Today's average is \(avg), above your usual \(Int(base.value)). Slow breathing (4 seconds in, 6 out, for 5 minutes) reliably lowers it.") }
            else { out.append("Today's average of \(avg) is close to your usual \(Int(base.value)).") }
        }
        let high = series.filter { $0.1 >= 80 }.count
        if high >= 3 { out.append("\(high) readings were in the high range. Caffeine, short sleep and long sitting are the usual drivers to check first.") }
        return out
    }

    var body: some View {
        let series = band.stressSeries(on: day)
        let values = series.map { $0.1 }
        List {
            Section {
                DayPicker(day: $day)
                if series.count > 1 { SeriesChart(data: band.samples(series), color: .teal, bars: true) }
                else { Text("Not enough readings for this day.").foregroundStyle(.secondary) }
            } footer: { Text("About one reading every 30 minutes. The bracelet derives stress from heart-rate variability; it is a wellness estimate, not a diagnosis.") }

            Section {
                LabeledContent("Average", value: values.isEmpty ? "–" : "\(values.reduce(0, +) / values.count)")
                LabeledContent("Highest", value: values.max().map { "\($0)" } ?? "–")
                LabeledContent("Lowest", value: values.min().map { "\($0)" } ?? "–")
                LabeledContent("Relaxed (1 to 29)", value: "\(values.filter { $0 < 30 }.count) readings")
                LabeledContent("Normal (30 to 59)", value: "\(values.filter { $0 >= 30 && $0 < 60 }.count) readings")
                LabeledContent("Medium (60 to 79)", value: "\(values.filter { $0 >= 60 && $0 < 80 }.count) readings")
                LabeledContent("High (80 and up)", value: "\(values.filter { $0 >= 80 }.count) readings")
            } header: { Text("Summary") } footer: {
                Text("Ranges follow the scale commonly used by apps for this bracelet family.")
            }

            Section {
                TrendChart(data: band.week(band.averageStress), color: .teal)
                Text("Average stress, last 7 days.").font(.caption).foregroundStyle(.secondary)
            } header: { Text("Trend") }

            Section {
                ForEach(StressInsights(band: band, store: store).lines, id: \.self) { line in
                    Label(line, systemImage: "chart.line.uptrend.xyaxis").font(.subheadline)
                }
            } header: { Text("What your data shows, last 7 days") } footer: {
                Text("These compare your own readings with your logged caffeine, sleep and training. They show associations, not proof of cause.")
            }

            Advice(items: advice(series))
        }
        .navigationTitle("Stress")
    }
}

struct HRVDetailView: View {
    @EnvironmentObject var band: BandData
    @State private var day = Date()

    private var advice: [String] {
        guard let now = band.averageHRV(on: day) else { return ["No HRV readings for this day yet."] }
        guard let base = band.baseline(before: day, band.averageHRV) else {
            return ["HRV only means something against your own baseline, which appears after 3 days of data."]
        }
        let ratio = Double(now) / base.value
        if ratio < 0.85 { return ["HRV is \(Int((1 - ratio) * 100))% below your average. That often follows hard training, poor sleep, alcohol or stress; favour an easy day."] }
        if ratio > 1.1 { return ["HRV is above your average, which usually goes with good recovery."] }
        return ["HRV is in your normal range (\(Int(base.value)) ms average over \(base.days) days)."]
    }

    var body: some View {
        let series = band.hrvSeries(on: day)
        let values = series.map { $0.1 }
        List {
            Section {
                DayPicker(day: $day)
                if series.count > 1 { SeriesChart(data: band.samples(series), color: .green) }
                else { Text("Not enough readings for this day.").foregroundStyle(.secondary) }
            } footer: { Text("Heart-rate variability in milliseconds, about one reading every 30 minutes. Higher generally means better recovered, but compare only with yourself.") }
            Section {
                LabeledContent("Average", value: values.isEmpty ? "–" : "\(values.reduce(0, +) / values.count) ms")
                LabeledContent("Highest", value: values.max().map { "\($0) ms" } ?? "–")
                LabeledContent("Lowest", value: values.min().map { "\($0) ms" } ?? "–")
            } header: { Text("Summary") }
            Section {
                TrendChart(data: band.week(band.averageHRV), color: .green)
                Text("Average HRV, last 7 days.").font(.caption).foregroundStyle(.secondary)
            } header: { Text("Trend") }
            Advice(items: advice)
        }
        .navigationTitle("HRV")
    }
}

struct SpO2DetailView: View {
    @EnvironmentObject var band: BandData
    @EnvironmentObject var ble: BLEManager
    @State private var day = Date()

    var body: some View {
        let series = band.spo2Series(on: day)
        let values = series.map { $0.1 }
        List {
            Section {
                DayPicker(day: $day)
                if series.count > 1 { SeriesChart(data: band.samples(series), color: .cyan) }
                else { Text("No hourly history for this day. History needs your QWatch Pro account in the Bracelet tab; a single reading is available below.").foregroundStyle(.secondary) }
            } footer: { Text("Hourly maximum recorded by the bracelet.") }
            Section {
                Button(ble.measuring ? "Measuring, keep your wrist still…" : "Measure blood oxygen now") { ble.measureSpO2() }
                    .disabled(!ble.isBand || ble.measuring || ble.syncing)
                if let v = ble.liveSpO2 { LabeledContent("Live reading", value: "\(v)%") }
                if ble.measureFailed, !ble.measuring {
                    Text("No reading. Tighten the band a little, rest your arm on a table and try again.").font(.caption).foregroundStyle(.orange)
                }
            } header: { Text("On demand") } footer: {
                Text("Takes up to 45 seconds. This works without the QWatch account; only the hourly history needs it.")
            }

            Section {
                LabeledContent("Highest", value: values.max().map { "\($0)%" } ?? "–")
                LabeledContent("Lowest hourly maximum", value: values.min().map { "\($0)%" } ?? "–")
            } header: { Text("Summary") }
            Advice(items: values.isEmpty ? [] : [
                (values.min() ?? 100) >= 95
                    ? "All hourly readings were 95% or higher, the usual healthy range."
                    : "Some readings were under 95%. Wrist sensors often read low when the band is loose or you are moving; if low values keep appearing at rest, mention it to a doctor."
            ])
        }
        .navigationTitle("Blood oxygen")
    }
}

// MARK: - Activity and map

struct ActivityDetailView: View {
    @EnvironmentObject var band: BandData
    @EnvironmentObject var store: Store
    @ObservedObject var tracker = LocationTracker.shared
    @State private var day = Date()

    private var hourly: [Sample] {
        let lo = Int(day.dayStart.timeIntervalSince1970)
        var buckets = [Int](repeating: 0, count: 24)
        for (key, slot) in band.steps where key >= lo && key < lo + 86400 {
            buckets[min(23, (key - lo) / 3600)] += slot.steps
        }
        return buckets.enumerated().map { Sample(time: day.dayStart.addingTimeInterval(Double($0.offset) * 3600), value: $0.element) }
    }

    private var advice: [String] {
        let steps = band.stepsTotal(on: day), goal = store.settings.stepGoal
        var out: [String] = []
        if steps >= goal { out.append("Goal reached: \(steps) of \(goal) steps.") }
        else if day.isSameDay(Date()) { out.append("\(goal - steps) steps to your goal, roughly \((goal - steps) / 110) minutes of brisk walking.") }
        let active = hourly.filter { $0.value >= 250 }.count
        out.append("You were active in \(active) hours of the day. Standing up for a few minutes every hour you are awake matters as much as the total.")
        return out
    }

    var body: some View {
        let steps = band.stepsTotal(on: day)
        let segments = tracker.segments(on: day)
        List {
            Section {
                DayPicker(day: $day)
                VStack(alignment: .leading, spacing: 4) {
                    Text("\(steps)").font(.system(size: 44, weight: .bold, design: .rounded))
                    Text("steps, \(String(format: "%.2f", Double(band.distanceM(on: day)) / 1000)) km by the bracelet").foregroundStyle(.secondary)
                }
                Chart(hourly) { s in
                    BarMark(x: .value("Hour", s.time, unit: .hour), y: .value("Steps", s.value)).foregroundStyle(.orange)
                }
                .frame(height: 160)
            } footer: { Text("Steps per hour. The bracelet estimates distance from step count, not GPS.") }

            Section {
                if segments.isEmpty {
                    Text("No route recorded for this day.").foregroundStyle(.secondary)
                } else {
                    Map(initialPosition: .automatic) {
                        ForEach(Array(segments.enumerated()), id: \.offset) { _, coords in
                            MapPolyline(coordinates: coords).stroke(.teal, lineWidth: 5)
                        }
                        UserAnnotation()
                    }
                    .frame(height: 320)
                    .listRowInsets(EdgeInsets())
                    LabeledContent("GPS distance", value: String(format: "%.2f km", tracker.distanceM(on: day) / 1000))
                }
                if day.isSameDay(Date()) {
                    Button(tracker.tracking ? "Stop recording route" : "Start recording route") {
                        tracker.tracking ? tracker.stop() : tracker.start()
                    }
                    .tint(tracker.tracking ? Color.red : Color.teal)
                }
                if tracker.denied {
                    Text("Location access is off. Turn it on in Settings, Leith Bracelet, Location.").font(.caption).foregroundStyle(.orange)
                }
            } header: { Text("Route map") } footer: {
                Text("The bracelet has no GPS, so the route comes from your iPhone. It records only between Start and Stop, keeps working with the screen locked, and stays on this phone. GPS uses noticeably more battery.")
            }

            Section {
                TrendChart(data: band.week { band.stepsTotal(on: $0) }, color: .orange)
                Text("Steps per day, last 7 days.").font(.caption).foregroundStyle(.secondary)
            } header: { Text("Trend") }

            Advice(items: advice)
        }
        .navigationTitle("Activity")
    }
}

// MARK: - Plan

struct PlanView: View {
    @EnvironmentObject var store: Store
    @EnvironmentObject var band: BandData

    var body: some View {
        let plan = Plan(store: store, band: band)
        let now = Date()
        List {
            if !plan.hasWeight {
                Section {
                    Label("Add your weight in the profile to make these figures personal.", systemImage: "exclamationmark.circle")
                        .foregroundStyle(.orange)
                }
            }
            Section {
                LabeledContent("Target today", value: "\(plan.waterMl) ml")
                LabeledContent("Logged so far", value: "\(store.hydrationMl(on: now)) ml")
                Text(plan.waterNote).font(.caption).foregroundStyle(.secondary)
                Button("Use \(plan.waterMl) ml as my daily goal") {
                    store.settings.addForTraining = false
                    store.settings.waterGoalMl = plan.waterMl
                }
            } header: { Text("Water") } footer: {
                Text("Spread it through the day: a glass on waking, one with each meal, about 500 ml in the 2 hours before training, and regular sips during it.")
            }

            Section {
                LabeledContent("Daily ceiling", value: "\(plan.caffeineMaxMg) mg")
                LabeledContent("Largest single dose", value: "\(plan.caffeineDoseMg) mg")
                LabeledContent("Logged today", value: "\(store.caffeineMg(on: now)) mg")
                LabeledContent("Last coffee today", value: plan.lastCoffee.map { "before \($0.timeText)" } ?? "none left")
                Text(plan.caffeineNote).font(.caption).foregroundStyle(.secondary)
                Text(plan.lastCoffeeNote).font(.caption).foregroundStyle(.secondary)
            } header: { HStack { Text("Coffee and caffeine"); EstimateBadge() } } footer: {
                Text("The cutoff keeps estimated active caffeine under 50 mg at bedtime and is never closer than 6 hours to bed. Before training, a dose 45 to 60 minutes ahead is the usual timing.")
            }

            Section {
                LabeledContent("Daily dose", value: "\(String(format: "%g", plan.creatineG)) g")
                LabeledContent("Today", value: store.creatineTaken(on: now) ? "taken" : "not yet")
                Text(plan.creatineNote).font(.caption).foregroundStyle(.secondary)
                Button("Use \(String(format: "%g", plan.creatineG)) g as my dose") { store.settings.creatineGrams = plan.creatineG }
            } header: { Text("Creatine") } footer: {
                Text("Take it with water; creatine draws water into muscle, so keep to your water target.")
            }

            Section {
                LabeledContent("Usual bedtime", value: plan.bedtime.timeText)
                LabeledContent("For 8 hours of sleep", value: "in bed by \(store.wake(on: now.addingDays(1)).addingTimeInterval(-8.25 * 3600).timeText)")
                Text(plan.sleepNote).font(.caption).foregroundStyle(.secondary)
            } header: { Text("Sleep") }

            Section {
                Text("These are general wellness guidelines applied to your own numbers. They are not medical advice, and they cannot account for health conditions or medication.")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
        .navigationTitle("My plan")
    }
}
