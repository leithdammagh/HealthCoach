import Foundation

/// CALCULATED sleep analysis for one night, built from the bracelet's stage data,
/// earlier nights, logged training and naps.
struct SleepAnalysis {
    var performance: Int        // asleep time against 8 hours
    var efficiency: Int         // asleep against time in bed
    var restorative: Int        // deep + REM share of sleep
    var consistency: Int?       // regularity of bedtime, nil under 3 nights
    var bedtimeSpreadMin: Int?
    var score: Int
    var debtMin: Int            // shortfall against 8 hours over the last 7 recorded nights
    var needTonightMin: Int
    var needParts: [String]
    var bedtimeTonight: Date

    init(night: SleepNight, band: BandData, store: Store, now: Date = Date()) {
        let asleep = night.asleepMinutes
        performance = min(100, asleep * 100 / 480)
        efficiency = night.inBedMinutes > 0 ? asleep * 100 / night.inBedMinutes : 0
        restorative = asleep > 0 ? (night.minutes(stage: 3) + night.minutes(stage: 4)) * 100 / asleep : 0

        // Consistency: spread of bedtimes over the last 7 nights, measured from noon.
        let recent = Array(band.nights.suffix(7).filter { $0.inBedMinutes >= 180 })
        if recent.count >= 3 {
            let cal = Calendar.current
            let offsets = recent.map { n -> Double in
                let c = cal.dateComponents([.hour, .minute], from: n.start)
                return Double((((c.hour ?? 0) * 60 + (c.minute ?? 0)) - 720 + 1440) % 1440)
            }
            let mean = offsets.reduce(0, +) / Double(offsets.count)
            let sd = (offsets.map { ($0 - mean) * ($0 - mean) }.reduce(0, +) / Double(offsets.count)).squareRoot()
            bedtimeSpreadMin = Int(sd.rounded())
            consistency = max(0, min(100, Int((100 - sd * 100 / 120).rounded())))
        } else {
            bedtimeSpreadMin = nil
            consistency = nil
        }

        // Score: duration matters most, then efficiency, restorative share and regularity.
        let effScore = Double(max(0, min(100, (efficiency - 70) * 4)))
        let restScore = Double(min(100, restorative * 100 / 45))
        if let c = consistency {
            score = Int((0.5 * Double(performance) + 0.2 * effScore + 0.15 * restScore + 0.15 * Double(c)).rounded())
        } else {
            score = Int((0.6 * Double(performance) + 0.22 * effScore + 0.18 * restScore).rounded())
        }

        debtMin = recent.reduce(0) { $0 + max(0, 480 - $1.asleepMinutes) }

        // Tonight's need: 8 hours, plus part of recent shortfall, plus training, minus naps.
        let last3 = recent.suffix(3)
        let recovery = last3.isEmpty ? 0 : min(90, last3.reduce(0) { $0 + max(0, 480 - $1.asleepMinutes) } / last3.count)
        let training = min(45, store.workouts(on: now).reduce(0) { $0 + $1.durationMin } / 4)
        let naps = min(60, store.napMinutes(on: now))
        needTonightMin = 480 + recovery + training - naps
        var parts = ["8h 00m base"]
        if recovery > 0 { parts.append("+\(recovery) min to recover recent short nights") }
        if training > 0 { parts.append("+\(training) min for today's training") }
        if naps > 0 { parts.append("−\(naps) min for today's naps") }
        needParts = parts
        bedtimeTonight = store.wake(on: now.addingDays(1)).addingTimeInterval(-Double(needTonightMin + 15) * 60)
    }
}

extension BandData {
    /// ESTIMATE: daytime stretches of at least 30 minutes with no steps and a heart
    /// rate close to resting. Sitting very still looks the same, so these are only
    /// suggestions to confirm.
    func possibleNaps(on day: Date) -> [(Date, Date)] {
        guard let rest = restingHR(on: day) else { return [] }
        let start = day.dayStart
        let mainNight = night(endingOn: day)
        var runs: [(Date, Date)] = []
        var runStart: Date?
        for slot in (9 * 4)..<(21 * 4) {
            let t0 = start.addingTimeInterval(Double(slot) * 900), t1 = t0.addingTimeInterval(900)
            let key = Int(t0.timeIntervalSince1970)
            let moved = (steps[key]?.steps ?? 0) > 0
            let beats = hr.filter { $0.key >= key && $0.key < key + 900 }.map { $0.value }
            let quiet = !moved && !beats.isEmpty && (beats.max() ?? 999) <= rest + 6 && t1 <= Date()
            let inNight = mainNight.map { t0 < $0.end && t1 > $0.start } ?? false
            if quiet && !inNight {
                if runStart == nil { runStart = t0 }
            } else if let s = runStart {
                if t0.timeIntervalSince(s) >= 1800 { runs.append((s, t0)) }
                runStart = nil
            }
        }
        if let s = runStart {
            let end = start.addingTimeInterval(21 * 3600)
            if end.timeIntervalSince(s) >= 1800 { runs.append((s, end)) }
        }
        return runs
    }

    func averageHR(from: Date, to: Date) -> Int? {
        let lo = Int(from.timeIntervalSince1970), hi = Int(to.timeIntervalSince1970)
        let v = hr.filter { $0.key >= lo && $0.key <= hi }.map { $0.value }
        return v.isEmpty ? nil : v.reduce(0, +) / v.count
    }
}

/// Stress patterns over the last 7 days. These are associations in your own
/// data, not proof of cause.
struct StressInsights {
    var lines: [String] = []

    init(band: BandData, store: Store, now: Date = Date()) {
        let lo = Int(now.addingDays(-7).timeIntervalSince1970)
        let all = band.stress.filter { $0.key >= lo }.map { (Date(timeIntervalSince1970: Double($0.key)), $0.value) }
        guard all.count >= 6 else {
            lines = ["Patterns need about a week of readings. So far there are \(all.count)."]
            return
        }
        func avg(_ xs: [Int]) -> Int? { xs.isEmpty ? nil : xs.reduce(0, +) / xs.count }
        let cal = Calendar.current

        if let latest = all.max(by: { $0.0 < $1.0 }) {
            let level = latest.1 < 30 ? "relaxed" : latest.1 < 60 ? "normal" : latest.1 < 80 ? "medium" : "high"
            lines.append("Latest reading: \(latest.1), in the \(level) range, at \(latest.0.formatted(date: .abbreviated, time: .shortened)).")
        }

        // Time of day
        let parts: [(String, ClosedRange<Int>)] = [("mornings", 6...11), ("afternoons", 12...17), ("evenings", 18...23)]
        let byPart = parts.compactMap { name, hours -> (String, Int)? in
            avg(all.filter { hours.contains(cal.component(.hour, from: $0.0)) }.map { $0.1 }).map { (name, $0) }
        }
        if let top = byPart.max(by: { $0.1 < $1.1 }), let low = byPart.min(by: { $0.1 < $1.1 }), top.1 - low.1 >= 5 {
            lines.append("Your stress runs highest in the \(top.0) (average \(top.1)) and lowest in the \(low.0) (average \(low.1)).")
        }

        // After caffeine
        let caffeine = store.drinks.filter { $0.caffeineMg > 0 }.map { $0.date }
        let after = all.filter { r in caffeine.contains { r.0 > $0 && r.0.timeIntervalSince($0) < 3 * 3600 } }.map { $0.1 }
        let other = all.filter { r in !caffeine.contains { r.0 > $0 && r.0.timeIntervalSince($0) < 3 * 3600 } }.map { $0.1 }
        if after.count >= 3, other.count >= 3, let a = avg(after), let o = avg(other) {
            if a - o >= 5 { lines.append("In the 3 hours after caffeine your stress averages \(a), against \(o) at other times. A smaller dose or an earlier one is worth testing.") }
            else { lines.append("Caffeine shows no clear effect on your stress so far (\(a) after, \(o) otherwise).") }
        }

        // After short sleep
        var shortDays: [Int] = [], normalDays: [Int] = []
        for offset in 0..<7 {
            let day = now.addingDays(-offset)
            guard let night = band.night(endingOn: day), let s = band.averageStress(on: day) else { continue }
            if night.asleepMinutes < 390 { shortDays.append(s) } else { normalDays.append(s) }
        }
        if let a = avg(shortDays), let o = avg(normalDays), shortDays.count >= 2, normalDays.count >= 2 {
            if a - o >= 5 { lines.append("After nights under 6h 30m your stress averages \(a), against \(o) after longer nights. Sleep is your strongest lever.") }
            else { lines.append("Short nights have not raised your stress noticeably so far (\(a) against \(o)).") }
        }

        // Training days
        var trainDays: [Int] = [], restDays: [Int] = []
        for offset in 0..<7 {
            let day = now.addingDays(-offset)
            guard let s = band.averageStress(on: day) else { continue }
            if store.workouts(on: day).isEmpty { restDays.append(s) } else { trainDays.append(s) }
        }
        if let a = avg(trainDays), let o = avg(restDays), trainDays.count >= 2, restDays.count >= 2 {
            lines.append(a < o - 4 ? "Training days are calmer for you: average \(a), against \(o) on rest days."
                         : a > o + 4 ? "Training days read higher (\(a) against \(o)). Hard sessions raise the reading for hours, which is normal."
                         : "Training days and rest days read about the same (\(a) and \(o)).")
        }

        // What to do now
        if let latest = all.max(by: { $0.0 < $1.0 }), now.timeIntervalSince(latest.0) < 2 * 3600, latest.1 >= 60 {
            lines.append("What to do now: 5 minutes of slow breathing (in for 4 seconds, out for 6), a glass of water, and a short walk if you have been sitting.")
        }
    }
}
