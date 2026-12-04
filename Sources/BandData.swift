import Foundation

struct StepSlot: Codable {
    var steps: Int
    var cal: Int
    var dist: Int
}

struct SleepSegment: Codable, Identifiable {
    var id = UUID()
    var stage: Int      // 2 light, 3 deep, 4 REM, 5 awake (as reported by the band)
    var minutes: Int

    var name: String {
        switch stage {
        case 2: return "Light"
        case 3: return "Deep"
        case 4: return "REM"
        default: return "Awake"
        }
    }
}

struct SleepNight: Codable, Identifiable {
    var id = UUID()
    var start: Date
    var segments: [SleepSegment]

    func minutes(stage: Int) -> Int { segments.filter { $0.stage == stage }.reduce(0) { $0 + $1.minutes } }
    var inBedMinutes: Int { segments.reduce(0) { $0 + $1.minutes } }
    var asleepMinutes: Int { inBedMinutes - minutes(stage: 5) }
    var end: Date { start.addingTimeInterval(Double(inBedMinutes) * 60) }
    var awakenings: Int { segments.filter { $0.stage == 5 }.count }
}

func hoursText(_ minutes: Int) -> String { "\(minutes / 60)h \(String(format: "%02d", minutes % 60))m" }

/// Everything read from the bracelet, kept in its own file on the phone.
/// Dictionary keys are epoch seconds of the sample.
final class BandData: ObservableObject {
    static let shared = BandData()

    @Published var hr: [Int: Int] = [:]
    @Published var stress: [Int: Int] = [:]
    @Published var hrv: [Int: Int] = [:]
    @Published var spo2: [Int: Int] = [:]
    @Published var steps: [Int: StepSlot] = [:]
    @Published var nights: [SleepNight] = []
    @Published var battery: Int?
    @Published var charging = false
    @Published var lastSync: Date?

    private struct Snapshot: Codable {
        var hr: [Int: Int]
        var stress: [Int: Int]
        var hrv: [Int: Int]
        var spo2: [Int: Int]
        var steps: [Int: StepSlot]
        var nights: [SleepNight]
        var battery: Int?
        var lastSync: Date?
    }

    var fileURL: URL {
        FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("band.json")
    }

    private init() { load() }

    func load() {
        if let data = try? Data(contentsOf: fileURL),
           let s = try? JSONDecoder().decode(Snapshot.self, from: data) {
            hr = s.hr; stress = s.stress; hrv = s.hrv; spo2 = s.spo2
            steps = s.steps; nights = s.nights; battery = s.battery; lastSync = s.lastSync
        }
    }

    func save() {
        let s = Snapshot(hr: hr, stress: stress, hrv: hrv, spo2: spo2, steps: steps,
                         nights: nights, battery: battery, lastSync: lastSync)
        if let data = try? JSONEncoder().encode(s) { try? data.write(to: fileURL, options: .atomic) }
    }

    func mergeNights(_ new: [SleepNight]) {
        for night in new {
            nights.removeAll { abs($0.start.timeIntervalSince(night.start)) < 3 * 3600 }
            nights.append(night)
        }
        nights.sort { $0.start < $1.start }
    }

    var hasData: Bool { !hr.isEmpty || !steps.isEmpty || !nights.isEmpty }

    // MARK: Sensor readings

    private func values(_ dict: [Int: Int], on day: Date) -> [(Date, Int)] {
        let lo = Int(day.dayStart.timeIntervalSince1970), hi = lo + 86400
        return dict.filter { $0.key >= lo && $0.key < hi }
            .sorted { $0.key < $1.key }
            .map { (Date(timeIntervalSince1970: Double($0.key)), $0.value) }
    }

    func hrSeries(on day: Date) -> [(Date, Int)] { values(hr, on: day) }
    func stressSeries(on day: Date) -> [(Date, Int)] { values(stress, on: day) }
    func hrvSeries(on day: Date) -> [(Date, Int)] { values(hrv, on: day) }
    func spo2Series(on day: Date) -> [(Date, Int)] { values(spo2, on: day) }

    func stepsTotal(on day: Date) -> Int {
        let lo = Int(day.dayStart.timeIntervalSince1970), hi = lo + 86400
        return steps.filter { $0.key >= lo && $0.key < hi }.reduce(0) { $0 + $1.value.steps }
    }

    func distanceM(on day: Date) -> Int {
        let lo = Int(day.dayStart.timeIntervalSince1970), hi = lo + 86400
        return steps.filter { $0.key >= lo && $0.key < hi }.reduce(0) { $0 + $1.value.dist }
    }

    /// The night that ended on the given day.
    func night(endingOn day: Date) -> SleepNight? {
        nights.last { $0.end.isSameDay(day) && $0.inBedMinutes >= 120 }
    }

    // MARK: Calculated values (not direct sensor readings)

    private func mean(_ xs: [Int]) -> Double? { xs.isEmpty ? nil : Double(xs.reduce(0, +)) / Double(xs.count) }

    /// CALCULATED: average of the lowest 10% of the day's heart-rate samples.
    func restingHR(on day: Date) -> Int? {
        let v = hrSeries(on: day).map { $0.1 }.sorted()
        guard v.count >= 12 else { return nil }
        return mean(Array(v.prefix(max(3, v.count / 10)))).map { Int($0.rounded()) }
    }

    func averageHRV(on day: Date) -> Int? { mean(hrvSeries(on: day).map { $0.1 }).map { Int($0.rounded()) } }
    func averageStress(on day: Date) -> Int? { mean(stressSeries(on: day).map { $0.1 }).map { Int($0.rounded()) } }

    /// Personal baseline from earlier days stored on the phone (needs 3 days).
    func baseline(before day: Date, _ metric: (Date) -> Int?) -> (value: Double, days: Int)? {
        let xs = (1...14).compactMap { metric(day.addingDays(-$0)) }
        guard xs.count >= 3, let m = mean(xs) else { return nil }
        return (m, xs.count)
    }

    struct Readiness {
        var score: Int
        var parts: [String]
    }

    /// CALCULATED score, 0 to 100. Returns nil until there is sleep data plus a
    /// 3-day personal baseline for resting heart rate and HRV.
    func readiness(on day: Date) -> Readiness? {
        guard let night = night(endingOn: day),
              let rhr = restingHR(on: day), let rhrBase = baseline(before: day, restingHR),
              let hrvNow = averageHRV(on: day), let hrvBase = baseline(before: day, averageHRV) else { return nil }
        let sleep = min(100, Double(night.asleepMinutes) / 480 * 100)
        let hrvScore = min(100, max(0, Double(hrvNow) / hrvBase.value * 70))
        let rhrScore = min(100, max(0, 70 - (Double(rhr) - rhrBase.value) * 5))
        let score = Int((0.4 * sleep + 0.35 * hrvScore + 0.25 * rhrScore).rounded())
        return Readiness(score: score, parts: [
            "Sleep \(hoursText(night.asleepMinutes)) against an 8h target",
            "HRV \(hrvNow) ms against your \(Int(hrvBase.value)) ms average",
            "Resting HR \(rhr) bpm against your \(Int(rhrBase.value)) bpm average",
        ])
    }

    var baselineDays: Int { (1...14).filter { restingHR(on: Date().addingDays(-$0)) != nil }.count }

    // MARK: Coach

    func tips(now: Date = Date(), store: Store) -> [Tip] {
        var tips: [Tip] = []
        if let night = night(endingOn: now) {
            if night.asleepMinutes < 360 {
                tips.append(Tip(symbol: "bed.double.fill", title: "Short night: \(hoursText(night.asleepMinutes))",
                                text: "Keep training light today and bring your caffeine cutoff forward so tonight can make up for it."))
            } else if night.asleepMinutes >= 450 {
                tips.append(Tip(symbol: "bed.double.fill", title: "Solid sleep: \(hoursText(night.asleepMinutes))",
                                text: "Deep \(hoursText(night.minutes(stage: 3))), REM \(hoursText(night.minutes(stage: 4))). A normal training day is reasonable."))
            }
            let late = store.drinks(on: now.addingDays(-1)).filter { $0.caffeineMg > 0 && $0.date > store.caffeineCutoff(on: now.addingDays(-1)) }
            if !late.isEmpty, night.asleepMinutes < 390 {
                tips.append(Tip(symbol: "cup.and.saucer.fill", title: "Late caffeine, shorter sleep",
                                text: "You logged caffeine after your cutoff yesterday and slept \(hoursText(night.asleepMinutes)). One night proves nothing, but it is worth watching."))
            }
        }
        if let rhr = restingHR(on: now), let base = baseline(before: now, restingHR), Double(rhr) > base.value + 5 {
            tips.append(Tip(symbol: "heart.fill", title: "Resting heart rate is up",
                            text: "\(rhr) bpm today against your usual \(Int(base.value)). Poor sleep, dehydration, stress or illness can all do this, so drink well and go easier.",
                            isEstimate: true))
        }
        if let latest = stressSeries(on: now).last, let base = baseline(before: now, averageStress), Double(latest.1) > base.value + 15 {
            tips.append(Tip(symbol: "waveform.path.ecg", title: "Stress above your usual",
                            text: "Latest reading \(latest.1) against your average \(Int(base.value)). Five minutes of slow breathing is a good reset. This is a wearable estimate, not a diagnosis."))
        }
        let hour = Calendar.current.component(.hour, from: now)
        if hasData, hour >= 18, stepsTotal(on: now) < 4000 {
            tips.append(Tip(symbol: "figure.walk", title: "Quiet day: \(stepsTotal(on: now)) steps",
                            text: "A 15-minute walk this evening helps recovery and sleep."))
        }
        return tips
    }
}
