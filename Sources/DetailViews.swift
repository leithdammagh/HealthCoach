import SwiftUI
import Charts
import MapKit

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
        var out: [StageSpan] = []
        for seg in night.segments {
            let end = t.addingTimeInterval(Double(seg.minutes) * 60)
            out.append(StageSpan(start: t, end: end, name: seg.name, stage: seg.stage))
            t = end
        }
        return out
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
        if asleep > 0, n.minutes(stage: 3) * 100 / asleep < 13 { out.append("Deep sleep was \(percent(n.minutes(stage: 3), asleep)) of the night, below the typical 13 to 23%. Late heavy meals, alcohol and hard training close to bed are common causes; a regular bedtime and daytime exercise raise it.") }
        if asleep > 0, n.minutes(stage: 4) * 100 / asleep < 18 { out.append("REM was \(percent(n.minutes(stage: 4), asleep)), below the typical 20 to 25%. REM comes mostly in the last hours, so cutting sleep short costs it first.") }
        let late = store.drinks.filter { $0.caffeineMg > 0 && $0.date < n.start && n.start.timeIntervalSince($0.date) < 8 * 3600 }
        if !late.isEmpty { out.append("You logged caffeine within 8 hours of falling asleep that night. Compare with nights when you stopped earlier.") }
        if out.isEmpty { out.append("Duration and stage balance are in the typical range. Keeping the same bedtime is the most useful habit to protect it.") }
        return out
    }

    private func rating(_ score: Int) -> String {
        score >= 85 ? "Excellent" : score >= 70 ? "Good" : score >= 55 ? "Fair" : "Poor"
    }

    /// Wake-ups with their times, plus what the bracelet shows about movement.
    private func wakeCard(_ n: SleepNight) -> some View {
        let awake = spans(n).filter { $0.stage == 5 }
        let lo = Int(n.start.timeIntervalSince1970), hi = Int(n.end.timeIntervalSince1970)
        let steps = band.steps.filter { $0.key >= lo && $0.key < hi }.reduce(0) { $0 + $1.value.steps }
        let beats = band.hr.filter { $0.key >= lo && $0.key <= hi }.sorted { $0.key < $1.key }.map { $0.value }
        let low = beats.min() ?? 0
        let spikes = beats.filter { low > 0 && $0 >= low + 15 }.count
        return Card(title: "Wake-ups and movement", symbol: "figure.walk.motion") {
            Row("Fell asleep", n.start.timeText)
            Row("Woke up for the day", n.end.timeText)
            if awake.isEmpty {
                Text("No wake-ups recorded during the night.").font(.subheadline).foregroundStyle(.secondary)
            }
            ForEach(awake) { span in
                Row("Awake", "\(span.start.timeText) to \(span.end.timeText), \(Int(span.end.timeIntervalSince(span.start) / 60)) min")
            }
            Divider()
            Row("Steps during the night", "\(steps)")
            Row("Restless moments", "\(spikes)")
            Footnote("The bracelet does not share its raw movement data. Steps during the night show when you got up, and restless moments count 5-minute readings where your heart rate was 15 bpm or more above the night's lowest, which usually goes with moving or light waking. Both are indirect signs.")
        }
    }

    private func nightPicker(_ n: SleepNight) -> some View {
        HStack {
            Button { index = min(nights.count - 1, index + 1) } label: { Image(systemName: "chevron.left").frame(width: 44, height: 44) }
                .disabled(index >= nights.count - 1)
            Spacer()
            Text("Night ending " + n.end.formatted(.dateTime.weekday(.wide).day().month(.abbreviated))).font(.headline)
            Spacer()
            Button { index = max(0, index - 1) } label: { Image(systemName: "chevron.right").frame(width: 44, height: 44) }
                .disabled(index == 0)
        }
        .padding(.horizontal, 6)
        .panel(radius: 16)
    }

    private func analysis(_ n: SleepNight) -> some View {
        let a = SleepAnalysis(night: n, band: band, store: store)
        return VStack(spacing: 16) {
            HStack(spacing: 18) {
                Ring(value: Double(a.score) / 100, text: "\(a.score)", label: "Sleep score", size: 118, line: 12).frame(width: 130)
                VStack(alignment: .leading, spacing: 6) {
                    Text(rating(a.score)).font(.headline).foregroundStyle(Theme.accent)
                    Text(hoursText(n.asleepMinutes)).font(.system(size: 38, weight: .bold, design: .rounded))
                    Text("asleep").foregroundStyle(.secondary)
                    Text("\(n.start.timeText) to \(n.end.timeText)").font(.subheadline).foregroundStyle(.secondary)
                    CalculatedBadge()
                }
                Spacer()
            }
            .padding()
            .panel()

            StatGrid(stats: [
                Stat("Performance", "\(a.performance)% of 8h"),
                Stat("Efficiency", "\(a.efficiency)%"),
                Stat("Restorative", "\(a.restorative)% deep + REM"),
                Stat("Consistency", a.consistency.map { "\($0)%" } ?? "needs 3 nights"),
                Stat("Sleep debt, 7 nights", hoursText(a.debtMin)),
                Stat("Woke up", "\(n.awakenings) times"),
                Stat("Naps that day", hoursText(store.napMinutes(on: n.end))),
                Stat("Total with naps", hoursText(n.asleepMinutes + store.napMinutes(on: n.end))),
            ])

            Card(title: "Tonight", symbol: "bed.double.fill") {
                Row("Sleep you need", hoursText(a.needTonightMin))
                Row("Be in bed by", a.bedtimeTonight.timeText)
                Footnote(a.needParts.joined(separator: ", ") + ". Worked back from your wake-up time in Settings.")
            }
        }
    }

    private func stages(_ n: SleepNight) -> some View {
        Card(title: "Stages through the night", symbol: "chart.bar.xaxis") {
            Chart(spans(n)) { span in
                BarMark(xStart: .value("Start", span.start), xEnd: .value("End", span.end), y: .value("Stage", span.name))
                    .foregroundStyle(color(span.stage))
                    .cornerRadius(3)
            }
            .chartYScale(domain: ["Awake", "REM", "Light", "Deep"])
            .frame(height: 180)
            Row("Deep", "\(hoursText(n.minutes(stage: 3)))  ·  \(percent(n.minutes(stage: 3), n.asleepMinutes))")
            Row("REM", "\(hoursText(n.minutes(stage: 4)))  ·  \(percent(n.minutes(stage: 4), n.asleepMinutes))")
            Row("Light", "\(hoursText(n.minutes(stage: 2)))  ·  \(percent(n.minutes(stage: 2), n.asleepMinutes))")
            Row("Awake", hoursText(n.minutes(stage: 5)))
            Footnote("Stages are the bracelet's estimate from movement and heart rate, not a lab measurement.")
        }
    }

    private func bodyCard(_ n: SleepNight) -> some View {
        let lo = Int(n.start.timeIntervalSince1970), hi = Int(n.end.timeIntervalSince1970)
        let hr = band.hr.filter { $0.key >= lo && $0.key <= hi }.map { $0.value }
        let hrv = band.hrv.filter { $0.key >= lo && $0.key <= hi }.map { $0.value }
        return Card(title: "Body during the night", symbol: "heart.fill") {
            Row("Lowest heart rate", hr.min().map { "\($0) bpm" } ?? "–")
            Row("Average heart rate", hr.isEmpty ? "–" : "\(hr.reduce(0, +) / hr.count) bpm")
            Row("Average HRV", hrv.isEmpty ? "–" : "\(hrv.reduce(0, +) / hrv.count) ms")
        }
    }

    var body: some View {
        Screen("Sleep") {
            if nights.isEmpty {
                Card(title: "No sleep data yet", symbol: "moon.zzz.fill") {
                    Text("Enter your QWatch Pro account in the Bracelet tab, then sync. The bracelet only releases sleep stages after that sign-in.")
                        .foregroundStyle(.secondary)
                }
                NapCard()
            } else {
                let n = nights[min(index, nights.count - 1)]
                nightPicker(n)
                analysis(n)
                stages(n)
                wakeCard(n)
                bodyCard(n)
                AdviceCard(items: advice(n))
                NapCard()
                Card(title: "Last 7 nights", symbol: "calendar") {
                    TrendChart(data: band.week { day in band.night(endingOn: day).map { $0.asleepMinutes } }, color: .indigo)
                    Footnote("Minutes asleep per night.")
                }
            }
        }
    }
}

struct NapCard: View {
    @EnvironmentObject var band: BandData
    @EnvironmentObject var store: Store

    private func summary(_ nap: Nap) -> String {
        guard let end = nap.end else { return "in progress" }
        let hr = band.averageHR(from: nap.start, to: end).map { ", avg \($0) bpm" } ?? ""
        return "\(nap.start.timeText) to \(end.timeText), \(nap.minutes) min\(hr)"
    }

    private var starter: some View {
        HStack(spacing: 10) {
            ForEach([20, 30, 90], id: \.self) { minutes in
                Button { store.startNap(plannedMin: minutes) } label: {
                    VStack(spacing: 2) {
                        Text("\(minutes)").font(.title3.bold())
                        Text("min").font(.caption2)
                    }
                    .frame(maxWidth: .infinity, minHeight: 56)
                    .foregroundStyle(.black)
                    .background(Theme.accent, in: RoundedRectangle(cornerRadius: 14))
                }
                .buttonStyle(.plain)
            }
            Button { store.startNap(plannedMin: 0) } label: {
                VStack(spacing: 2) {
                    Image(systemName: "bell.slash.fill")
                    Text("no alarm").font(.caption2)
                }
                .frame(maxWidth: .infinity, minHeight: 56)
                .panel(radius: 14)
            }
            .buttonStyle(.plain)
        }
    }

    var body: some View {
        let today = Date()
        let logged = store.naps(on: today).filter { $0.end != nil }
        let possible = band.possibleNaps(on: today).filter { p in
            !store.naps(on: today).contains { $0.start < p.1 && ($0.end ?? Date()) > p.0 }
        }
        Card(title: "Naps", symbol: "powersleep") {
            if let nap = store.activeNap {
                Text("Napping since \(nap.start.timeText)").font(.headline)
                BigButton(title: "I'm awake", symbol: "sun.max.fill", color: .orange) { store.endNap() }
            } else {
                Text("Start a nap").font(.subheadline).foregroundStyle(.secondary)
                starter
            }
            ForEach(logged) { nap in
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(nap.detected ? "Nap (detected)" : "Nap").font(.subheadline.bold())
                        Text(summary(nap)).font(.caption).foregroundStyle(.secondary)
                    }
                    Spacer()
                    Button { store.removeNap(nap.id) } label: { Image(systemName: "trash").frame(width: 40, height: 40) }
                        .tint(Color.red)
                }
            }
            ForEach(Array(possible.enumerated()), id: \.offset) { _, p in
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        HStack { Text("Possible nap").font(.subheadline.bold()); EstimateBadge() }
                        Text("\(p.0.timeText) to \(p.1.timeText)").font(.caption).foregroundStyle(.secondary)
                    }
                    Spacer()
                    Button("Confirm") { store.addNap(start: p.0, end: p.1, detected: true) }.buttonStyle(.borderedProminent)
                }
            }
            Footnote("Timed naps alert you when they are up. Possible naps are found after a sync: 30 minutes or more with no steps and a heart rate near resting. Sitting very still looks the same, so they need your confirmation. Naps reduce tonight's sleep need.")
        }
    }
}

// MARK: - Heart rate

struct HeartDetailView: View {
    @EnvironmentObject var band: BandData
    @EnvironmentObject var store: Store
    @EnvironmentObject var ble: BLEManager
    @State private var day = Date()

    private func zones(_ values: [Int]) -> [Stat] {
        guard store.settings.age > 0 else { return [] }
        let maxHR = Double(220 - store.settings.age)
        let names = ["Rest, under 50%", "Zone 1, 50 to 60%", "Zone 2, 60 to 70%", "Zone 3, 70 to 80%", "Zone 4, 80 to 90%", "Zone 5, over 90%"]
        var counts = [Int](repeating: 0, count: 6)
        for v in values {
            let r = Double(v) / maxHR
            var i = 5
            if r < 0.5 { i = 0 } else if r < 0.6 { i = 1 } else if r < 0.7 { i = 2 } else if r < 0.8 { i = 3 } else if r < 0.9 { i = 4 }
            counts[i] += 5
        }
        return zip(names, counts).map { Stat($0.0, "\($0.1) min") }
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
        let z = zones(values)
        Screen("Heart rate") {
            DayPicker(day: $day)
            Hero(symbol: "heart.fill", color: .red, value: values.last.map { "\($0)" } ?? "–", unit: "bpm",
                 caption: series.last.map { "latest reading, \($0.0.timeText)" } ?? "no readings this day")

            BigButton(title: ble.measuring ? "Measuring, keep still…" : "Measure now", symbol: "waveform.path.ecg", color: .red,
                      disabled: !ble.isBand || ble.measuring || ble.syncing) { ble.measureHeartRate() }
            if let bpm = ble.liveHR { Row("Live reading", "\(bpm) bpm").padding(.horizontal, 4) }

            if series.count > 1 {
                Card(title: "Through the day", symbol: "chart.xyaxis.line") {
                    SeriesChart(data: band.samples(series), color: .red)
                    Footnote("One reading every 5 minutes, recorded by the bracelet.")
                }
            }

            StatGrid(stats: [
                Stat("Lowest", values.min().map { "\($0) bpm" } ?? "–"),
                Stat("Highest", values.max().map { "\($0) bpm" } ?? "–"),
                Stat("Average", values.isEmpty ? "–" : "\(values.reduce(0, +) / values.count) bpm"),
                Stat("Resting (calculated)", band.restingHR(on: day).map { "\($0) bpm" } ?? "–"),
            ])

            if !z.isEmpty {
                Card(title: "Time in zones", symbol: "flame.fill") {
                    ForEach(z) { stat in Row(stat.label, stat.value) }
                    Footnote("Estimate: zones use a maximum of 220 minus your age (\(220 - store.settings.age) bpm), and each reading counts as 5 minutes.")
                }
            }

            AdviceCard(items: advice)

            Card(title: "Resting heart rate, 7 days", symbol: "calendar") {
                TrendChart(data: band.week(band.restingHR), color: .red)
                Footnote("Calculated as the average of each day's lowest 10% of readings.")
            }
        }
    }
}

// MARK: - Stress

struct StressDetailView: View {
    @EnvironmentObject var band: BandData
    @EnvironmentObject var store: Store
    @State private var day = Date()

    private func level(_ v: Int) -> String { v < 30 ? "Relaxed" : v < 60 ? "Normal" : v < 80 ? "Medium" : "High" }

    private func advice(_ series: [(Date, Int)]) -> [String] {
        guard let peak = series.max(by: { $0.1 < $1.1 }) else { return [] }
        var out = ["Your highest reading was \(peak.1) at \(peak.0.timeText). Note what you were doing then; patterns show within a week or two."]
        if let avg = band.averageStress(on: day), let base = band.baseline(before: day, band.averageStress), Double(avg) > base.value + 10 {
            out.append("Today's average is \(avg), above your usual \(Int(base.value)). Slow breathing, 4 seconds in and 6 out for 5 minutes, reliably lowers it.")
        }
        if series.filter({ $0.1 >= 80 }).count >= 3 {
            out.append("Several readings were in the high range. Caffeine, short sleep and long sitting are the usual drivers to check first.")
        }
        return out
    }

    private var insights: some View {
        Card(title: "What your data shows", symbol: "chart.line.uptrend.xyaxis") {
            ForEach(StressInsights(band: band, store: store).lines, id: \.self) { line in
                HStack(alignment: .top, spacing: 10) {
                    Image(systemName: "circle.fill").font(.system(size: 6)).foregroundStyle(Theme.accent).padding(.top, 7)
                    Text(line).font(.subheadline).fixedSize(horizontal: false, vertical: true)
                }
            }
            Footnote("Last 7 days, compared with your logged caffeine, sleep and training. Associations, not proof of cause.")
        }
    }

    var body: some View {
        let series = band.stressSeries(on: day)
        let values = series.map { $0.1 }
        Screen("Stress") {
            DayPicker(day: $day)
            Hero(symbol: "brain.head.profile", color: .teal, value: values.last.map { "\($0)" } ?? "–",
                 unit: values.last.map { level($0) } ?? "",
                 caption: series.last.map { "latest reading, \($0.0.timeText)" } ?? "no readings this day")
            insights
            if series.count > 1 {
                Card(title: "Through the day", symbol: "chart.bar.fill") {
                    SeriesChart(data: band.samples(series), color: .teal, bars: true)
                    Footnote("About one reading every 30 minutes, derived by the bracelet from heart-rate variability. A wellness estimate, not a diagnosis.")
                }
            }
            StatGrid(stats: [
                Stat("Average", values.isEmpty ? "–" : "\(values.reduce(0, +) / values.count)"),
                Stat("Highest", values.max().map { "\($0)" } ?? "–"),
                Stat("Relaxed, 1 to 29", "\(values.filter { $0 < 30 }.count) readings"),
                Stat("Normal, 30 to 59", "\(values.filter { $0 >= 30 && $0 < 60 }.count) readings"),
                Stat("Medium, 60 to 79", "\(values.filter { $0 >= 60 && $0 < 80 }.count) readings"),
                Stat("High, 80 and up", "\(values.filter { $0 >= 80 }.count) readings"),
            ])
            AdviceCard(items: advice(series))
            Card(title: "Average stress, 7 days", symbol: "calendar") {
                TrendChart(data: band.week(band.averageStress), color: .teal)
            }
        }
    }
}

// MARK: - HRV

struct HRVDetailView: View {
    @EnvironmentObject var band: BandData
    @State private var day = Date()

    private var advice: [String] {
        guard let now = band.averageHRV(on: day) else { return [] }
        guard let base = band.baseline(before: day, band.averageHRV) else {
            return ["HRV only means something against your own baseline, which appears after 3 days of data."]
        }
        let ratio = Double(now) / base.value
        if ratio < 0.85 { return ["HRV is \(Int((1 - ratio) * 100))% below your average. That often follows hard training, poor sleep, alcohol or stress; favour an easy day."] }
        if ratio > 1.1 { return ["HRV is above your average, which usually goes with good recovery. A harder session is reasonable."] }
        return ["HRV is in your normal range (\(Int(base.value)) ms average over \(base.days) days)."]
    }

    var body: some View {
        let series = band.hrvSeries(on: day)
        let values = series.map { $0.1 }
        Screen("HRV and readiness") {
            DayPicker(day: $day)
            Hero(symbol: "waveform.path.ecg", color: .green, value: band.averageHRV(on: day).map { "\($0)" } ?? "–", unit: "ms",
                 caption: "average heart-rate variability")
            if let r = band.readiness(on: day) {
                Card(title: "Readiness \(r.score)%", symbol: "bolt.heart.fill") {
                    ForEach(r.parts, id: \.self) { Text("• \($0)").font(.subheadline) }
                    HStack { CalculatedBadge(); Spacer() }
                }
            }
            if series.count > 1 {
                Card(title: "Through the day", symbol: "chart.xyaxis.line") {
                    SeriesChart(data: band.samples(series), color: .green)
                    Footnote("About one reading every 30 minutes. Higher generally means better recovered, but compare only with yourself.")
                }
            }
            StatGrid(stats: [
                Stat("Highest", values.max().map { "\($0) ms" } ?? "–"),
                Stat("Lowest", values.min().map { "\($0) ms" } ?? "–"),
                Stat("Your baseline", band.baseline(before: day, band.averageHRV).map { "\(Int($0.value)) ms" } ?? "needs 3 days"),
                Stat("Readings", "\(values.count)"),
            ])
            AdviceCard(items: advice)
            Card(title: "Average HRV, 7 days", symbol: "calendar") {
                TrendChart(data: band.week(band.averageHRV), color: .green)
            }
        }
    }
}

// MARK: - Blood oxygen

struct SpO2DetailView: View {
    @EnvironmentObject var band: BandData
    @EnvironmentObject var ble: BLEManager
    @State private var day = Date()

    private func advice(_ values: [Int]) -> [String] {
        guard let lowest = values.min() else { return [] }
        if lowest >= 95 { return ["All readings were 95% or higher, the usual healthy range."] }
        return ["Some readings were under 95%. Wrist sensors often read low when the band is loose or you are moving; if low values keep appearing at rest, mention it to a doctor."]
    }

    var body: some View {
        let series = band.spo2Series(on: day)
        let values = series.map { $0.1 }
        Screen("Blood oxygen") {
            DayPicker(day: $day)
            Hero(symbol: "lungs.fill", color: .cyan, value: values.last.map { "\($0)" } ?? "–", unit: "%",
                 caption: series.last.map { "latest reading, \($0.0.timeText)" } ?? "no readings this day")

            BigButton(title: ble.measuring ? "Measuring, keep your wrist still…" : "Measure now", symbol: "lungs.fill", color: .cyan,
                      disabled: !ble.isBand || ble.measuring || ble.syncing) { ble.measureSpO2() }
            if ble.measureFailed, !ble.measuring {
                Footnote("No reading. Tighten the band a little, rest your arm on a table and try again.")
            }
            Footnote("Takes up to 45 seconds and works without the QWatch account. Only the hourly history needs the account.")

            if series.count > 1 {
                Card(title: "Through the day", symbol: "chart.xyaxis.line") {
                    SeriesChart(data: band.samples(series), color: .cyan)
                    Footnote("Hourly maximum recorded by the bracelet.")
                }
            }
            StatGrid(stats: [
                Stat("Highest", values.max().map { "\($0)%" } ?? "–"),
                Stat("Lowest", values.min().map { "\($0)%" } ?? "–"),
            ])
            AdviceCard(items: advice(values))
        }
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
        out.append("You were active in \(active) hours of the day. A few minutes on your feet every waking hour matters as much as the total.")
        return out
    }

    private var mapCard: some View {
        let segments = tracker.segments(on: day)
        return Card(title: "Route map", symbol: "map.fill") {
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
                .clipShape(RoundedRectangle(cornerRadius: 16))
                Row("GPS distance", String(format: "%.2f km", tracker.distanceM(on: day) / 1000))
            }
            if day.isSameDay(Date()) {
                BigButton(title: tracker.tracking ? "Stop recording" : "Start recording my route",
                          symbol: tracker.tracking ? "stop.fill" : "location.fill",
                          color: tracker.tracking ? Color.red : Theme.accent) {
                    if tracker.tracking { tracker.stop() } else { tracker.start() }
                }
            }
            if tracker.denied {
                Footnote("Location access is off. Turn it on in Settings, Leith Bracelet, Location.")
            }
            Footnote("The bracelet has no GPS, so the route comes from your iPhone. It records only between Start and Stop, keeps going with the screen locked, and stays on this phone. GPS uses noticeably more battery.")
        }
    }

    var body: some View {
        let steps = band.stepsTotal(on: day)
        Screen("Activity") {
            DayPicker(day: $day)
            Hero(symbol: "figure.walk", color: .orange, value: "\(steps)", unit: "steps",
                 caption: String(format: "%.2f km by the bracelet · goal %d", Double(band.distanceM(on: day)) / 1000, store.settings.stepGoal))
            Card(title: "Steps per hour", symbol: "chart.bar.fill") {
                Chart(hourly) { s in
                    BarMark(x: .value("Hour", s.time, unit: .hour), y: .value("Steps", s.value))
                        .foregroundStyle(Color.orange.gradient).cornerRadius(3)
                }
                .frame(height: 170)
                Footnote("The bracelet estimates distance from step count, not GPS.")
            }
            mapCard
            AdviceCard(items: advice)
            Card(title: "Steps, 7 days", symbol: "calendar") {
                TrendChart(data: band.week { band.stepsTotal(on: $0) }, color: .orange)
            }
        }
    }
}

// MARK: - Plan

struct PlanView: View {
    @EnvironmentObject var store: Store
    @EnvironmentObject var band: BandData

    var body: some View {
        let plan = Plan(store: store, band: band)
        let now = Date()
        Screen("My plan") {
            if !plan.hasWeight {
                Card(title: "Make it personal", symbol: "exclamationmark.circle.fill") {
                    Text("Add your weight in the profile. Until then these are generic adult figures.").font(.subheadline)
                }
            }
            Card(title: "Water", symbol: "drop.fill") {
                Row("Target today", "\(plan.waterMl) ml")
                Row("Logged so far", "\(store.hydrationMl(on: now)) ml")
                Footnote(plan.waterNote + ". Spread it out: a glass on waking, one with each meal, about 500 ml in the 2 hours before training, sips during it.")
                BigButton(title: "Use \(plan.waterMl) ml as my goal", symbol: "checkmark") {
                    store.settings.addForTraining = false
                    store.settings.waterGoalMl = plan.waterMl
                }
            }
            Card(title: "Coffee and caffeine", symbol: "cup.and.saucer.fill") {
                Row("Last coffee today", plan.lastCoffee.map { "before \($0.timeText)" } ?? "none left")
                Row("Daily ceiling", "\(plan.caffeineMaxMg) mg")
                Row("Largest single dose", "\(plan.caffeineDoseMg) mg")
                Row("Logged today", "\(store.caffeineMg(on: now)) mg")
                HStack { EstimateBadge(); Spacer() }
                Footnote(plan.lastCoffeeNote + " The cutoff keeps estimated active caffeine under 50 mg at bedtime and is never closer than 6 hours to bed. " + plan.caffeineNote)
            }
            Card(title: "Creatine", symbol: "pills.fill") {
                Row("Daily dose", "\(String(format: "%g", plan.creatineG)) g")
                Row("Today", store.creatineTaken(on: now) ? "taken" : "not yet")
                Footnote(plan.creatineNote + " Take it with water and keep to your water target.")
                BigButton(title: "Use \(String(format: "%g", plan.creatineG)) g as my dose", symbol: "checkmark") {
                    store.settings.creatineGrams = plan.creatineG
                }
            }
            Card(title: "Sleep", symbol: "moon.stars.fill") {
                Row("Usual bedtime", plan.bedtime.timeText)
                Row("For 8 hours", "in bed by \(store.wake(on: now.addingDays(1)).addingTimeInterval(-8.25 * 3600).timeText)")
                Footnote(plan.sleepNote)
            }
            Footnote("General wellness guidelines applied to your own numbers. Not medical advice; they cannot account for health conditions or medication.")
        }
    }
}

// MARK: - Insights

struct InsightsView: View {
    @EnvironmentObject var store: Store
    @EnvironmentObject var band: BandData

    private func group(_ title: String, _ symbol: String, _ findings: [Finding], _ have: String, _ general: [String]) -> some View {
        Card(title: title, symbol: symbol) {
            Text("From your data").font(.caption.bold()).foregroundStyle(Theme.accent)
            if findings.isEmpty {
                Text("Nothing clear yet. \(have) A comparison appears once there are at least 3 days on each side of it.")
                    .font(.subheadline).foregroundStyle(.secondary)
            }
            ForEach(findings) { f in
                Text("• " + f.text).font(.subheadline).fixedSize(horizontal: false, vertical: true)
            }
            Divider()
            Text("What generally works").font(.caption.bold()).foregroundStyle(.secondary)
            ForEach(general, id: \.self) { line in
                Text("• " + line).font(.subheadline).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private func shortcut(_ title: String, _ symbol: String) -> some View {
        VStack(spacing: 6) {
            Image(systemName: symbol).font(.title3).foregroundStyle(Theme.accent)
            Text(title).font(.caption.bold())
        }
        .frame(maxWidth: .infinity, minHeight: 68)
        .panel(radius: 16)
    }

    private var goalsCard: some View {
        let goals = Goals(store: store, band: band)
        return Card(title: "Your personal goals", symbol: "target") {
            if !goals.ready {
                ProgressView(value: Double(min(3, goals.daysCollected)) / 3) {
                    Text("Learning your baseline: day \(min(3, goals.daysCollected)) of 3").font(.subheadline.bold())
                }
                Text("After 3 full days of bracelet data the app sets goals from your own averages instead of generic targets, and keeps adjusting them every day.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            ForEach(goals.items) { g in
                HStack(alignment: .top, spacing: 12) {
                    Image(systemName: g.symbol).foregroundStyle(Theme.accent).frame(width: 26)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("\(g.title): \(g.target)").font(.subheadline.bold())
                        Text(g.basis).font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
            if goals.ready { HStack { CalculatedBadge(); Spacer() } }
        }
    }

    private func pillars(_ balance: Balance) -> some View {
        Card(title: "Balance today", symbol: "circle.hexagongrid.fill") {
            ForEach(balance.pillars) { p in
                VStack(alignment: .leading, spacing: 4) {
                    HStack {
                        Label(p.name, systemImage: p.symbol).font(.subheadline.bold())
                        Spacer()
                        Text(p.score.map { "\($0)" } ?? "no data").font(.subheadline).foregroundStyle(.secondary)
                    }
                    ProgressView(value: Double(p.score ?? 0) / 100)
                    Text(p.basis).font(.caption2).foregroundStyle(.secondary)
                }
            }
            HStack { CalculatedBadge(); Spacer() }
        }
    }

    var body: some View {
        let insights = Insights(store: store, band: band)
        let balance = Balance(store: store, band: band)
        Screen("Coach") {
            HStack(spacing: 10) {
                NavigationLink { AICoachView() } label: { shortcut("Ask AI", "sparkles") }
                NavigationLink { WeeklyView() } label: { shortcut("Week", "calendar") }
                NavigationLink { BreathingView() } label: { shortcut("Breathe", "wind") }
            }
            .buttonStyle(.plain)
            StrainCard()
            ActionsCard(limit: 12)
            goalsCard
            pillars(balance)
            if let f = balance.focus {
                Card(title: "Focus today: \(f.name)", symbol: "scope") {
                    Text(f.focus).font(.subheadline)
                }
            }
            group("Deeper sleep", "moon.stars.fill", insights.sleep, "You have \(insights.nights) recorded nights.", [
                "Keep the same bedtime and wake time, weekends included.",
                "Stop caffeine at your cutoff and avoid alcohol in the evening; both cut deep sleep.",
                "Train earlier in the day and finish hard sessions at least 3 hours before bed.",
                "Sleep in a cool, dark, quiet room.",
            ])
            group("Lower stress", "leaf.fill", insights.stress, "You have \(insights.stressDays) days of stress readings.", [
                "Slow breathing for 5 minutes, longer out than in.",
                "Daily movement and daylight, ideally a walk outside in the morning.",
                "Enough sleep: short nights raise next-day stress for most people.",
            ])
            group("More energy", "bolt.fill", insights.energy, "You have \(insights.energyDays) energy check-ins.", [
                "Sleep comes first; nothing replaces it.",
                "Drink to your water target and eat carbs before training.",
                "A 20-minute nap before 3 pm restores alertness without hurting the night.",
            ])
            Footnote("Findings compare your own days over the last 30 days. They are associations, not proof of cause, and they sharpen as more days are recorded. Answer the daily check-in on Today to feed the energy and calm pillars.")
        }
    }
}
