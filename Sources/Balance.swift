import Foundation

struct Pillar: Identifiable {
    let id = UUID()
    let name: String
    let symbol: String
    let score: Int?
    let basis: String
    let focus: String
}

/// CALCULATED balance score: four pillars, each the average of whatever inputs
/// exist that day. A pillar with no data stays empty instead of being guessed.
struct Balance {
    var pillars: [Pillar]

    var total: Int? {
        let xs = pillars.compactMap { $0.score }
        return xs.isEmpty ? nil : xs.reduce(0, +) / xs.count
    }

    /// The weakest pillar today, which is where attention pays off most.
    var focus: Pillar? { pillars.filter { $0.score != nil }.min { ($0.score ?? 0) < ($1.score ?? 0) } }

    init(store: Store, band: BandData, now: Date = Date()) {
        func mean(_ xs: [Int?]) -> Int? {
            let v = xs.compactMap { $0 }
            return v.isEmpty ? nil : v.reduce(0, +) / v.count
        }
        let check = store.checkIn(on: now)
        let night = band.night(endingOn: now)
        let sleepScore = night.map { SleepAnalysis(night: $0, band: band, store: store, now: now).score }
        let stress = band.averageStress(on: now)
        let week = (0..<7).reduce(0) { $0 + store.workouts(on: now.addingDays(-$1)).count }
        let steps: Int? = band.hasData ? min(100, band.stepsTotal(on: now) * 100 / max(1, store.settings.stepGoal)) : nil
        let water = min(100, store.hydrationMl(on: now) * 100 / max(1, store.goalMl(on: now)))

        pillars = [
            Pillar(name: "Sleep", symbol: "moon.stars.fill", score: sleepScore,
                   basis: "Last night's sleep score",
                   focus: "Protect tonight: be in bed on time, stop caffeine at your cutoff, and keep the room cool and dark."),
            Pillar(name: "Calm", symbol: "leaf.fill",
                   score: mean([stress.map { max(0, 100 - $0) }, check.mood > 0 ? check.mood * 20 : nil]),
                   basis: "Today's stress readings and your mood check-in",
                   focus: "Take two 5-minute breathing breaks today and a short walk outside; both lower the stress reading within the hour."),
            Pillar(name: "Energy", symbol: "bolt.fill",
                   score: mean([band.readiness(on: now)?.score, check.energy > 0 ? check.energy * 20 : nil,
                                night.map { min(100, $0.asleepMinutes * 100 / 480) }]),
                   basis: "Readiness, last night's duration and your energy check-in",
                   focus: "Keep today's training light, drink to your water target, and eat carbs before any session."),
            Pillar(name: "Body", symbol: "figure.strengthtraining.traditional",
                   score: mean([steps, water, min(100, week * 34)]),
                   basis: "Steps, water and training sessions over 7 days",
                   focus: "Move more today: a 20-minute walk and your water target lift this pillar fastest."),
        ]
    }
}

struct Finding: Identifiable {
    let id = UUID()
    let text: String
    let size: Double
    let days: Int
}

/// Compares your own days against each other. Every finding is an association
/// in your data over the last 30 days, never proof of cause.
struct Insights {
    var sleep: [Finding] = []
    var stress: [Finding] = []
    var energy: [Finding] = []
    var nights = 0
    var stressDays = 0
    var energyDays = 0

    private static func compare(_ rows: [(Bool, Double)], _ make: (Int, Int) -> String) -> Finding? {
        let yes = rows.filter { $0.0 }.map { $0.1 }, no = rows.filter { !$0.0 }.map { $0.1 }
        guard yes.count >= 3, no.count >= 3 else { return nil }
        let a = yes.reduce(0, +) / Double(yes.count), b = no.reduce(0, +) / Double(no.count)
        guard abs(a - b) >= max(3, 0.08 * max(a, b)) else { return nil }
        return Finding(text: make(Int(a.rounded()), Int(b.rounded())), size: abs(a - b) / max(1, max(a, b)), days: rows.count)
    }

    init(store: Store, band: BandData, now: Date = Date()) {
        var deep: [(day: Date, value: Double, start: Date)] = []
        var stressRows: [(Date, Double)] = []
        var energyRows: [(Date, Double)] = []
        for offset in 0..<30 {
            let day = now.addingDays(-offset)
            if let n = band.night(endingOn: day) { deep.append((day, Double(n.minutes(stage: 3)), n.start)) }
            if let s = band.averageStress(on: day) { stressRows.append((day, Double(s))) }
            let e = store.checkIn(on: day).energy
            if e > 0 { energyRows.append((day, Double(e * 20))) }
        }
        nights = deep.count
        stressDays = stressRows.count
        energyDays = energyRows.count

        func logged(_ day: Date) -> Bool { !store.drinks(on: day).isEmpty }
        func lateCaffeine(_ day: Date) -> Bool {
            store.drinks(on: day).contains { $0.caffeineMg > 0 && $0.date > store.caffeineCutoff(on: day) }
        }
        func trained(_ day: Date) -> Bool { !store.workouts(on: day).isEmpty }
        func active(_ day: Date) -> Bool { band.stepsTotal(on: day) >= 8000 }
        func hydrated(_ day: Date) -> Bool { store.hydrationMl(on: day) * 10 >= store.goalMl(on: day) * 8 }
        func shortNight(_ day: Date) -> Bool? { band.night(endingOn: day).map { $0.asleepMinutes < 390 } }

        // Deep sleep, against what happened the day before.
        var out: [Finding?] = []
        let prev: (Date) -> Date = { $0.addingDays(-1) }
        out.append(Self.compare(deep.filter { logged(prev($0.day)) }.map { (lateCaffeine(prev($0.day)), $0.value) }) {
            "After caffeine past your cutoff you average \($0) min of deep sleep, against \($1) min otherwise."
        })
        out.append(Self.compare(deep.map { (trained(prev($0.day)), $0.value) }) {
            "After training days you average \($0) min of deep sleep, against \($1) min after rest days."
        })
        out.append(Self.compare(deep.map { (active(prev($0.day)), $0.value) }) {
            "After days with 8,000 steps or more you average \($0) min of deep sleep, against \($1) min after quieter days."
        })
        out.append(Self.compare(deep.filter { logged(prev($0.day)) }.map { (hydrated(prev($0.day)), $0.value) }) {
            "After days when you reached 80% of your water goal you average \($0) min of deep sleep, against \($1) min otherwise."
        })
        if deep.count >= 6 {
            let cal = Calendar.current
            let offsets = deep.map { d -> Int in
                let c = cal.dateComponents([.hour, .minute], from: d.start)
                return (((c.hour ?? 0) * 60 + (c.minute ?? 0)) - 720 + 1440) % 1440
            }
            let median = offsets.sorted()[offsets.count / 2]
            out.append(Self.compare(zip(deep, offsets).map { ($0.1 < median, $0.0.value) }) {
                "On your earlier bedtimes you average \($0) min of deep sleep, against \($1) min on later ones."
            })
        }
        for habit in Journal.habits {
            let answered = deep.filter { store.journalAnswered(prev($0.day)) }
            let rows = answered.map { (store.hasHabit(habit, on: prev($0.day)), $0.value) }
            out.append(Self.compare(rows) { "After days with \(habit.lowercased()) you average \($0) min of deep sleep, against \($1) min otherwise." })
        }
        sleep = out.compactMap { $0 }.sorted { $0.size > $1.size }

        // Stress, against the same day.
        out = []
        out.append(Self.compare(stressRows.compactMap { r in shortNight(r.0).map { ($0, r.1) } }) {
            "After nights under 6h 30m your stress averages \($0), against \($1) after longer nights."
        })
        out.append(Self.compare(stressRows.filter { logged($0.0) }.map { (store.caffeineMg(on: $0.0) >= 200, $0.1) }) {
            "On days with 200 mg of caffeine or more your stress averages \($0), against \($1) on lighter days."
        })
        out.append(Self.compare(stressRows.map { (trained($0.0), $0.1) }) {
            "On training days your stress averages \($0), against \($1) on rest days."
        })
        out.append(Self.compare(stressRows.map { (active($0.0), $0.1) }) {
            "On days with 8,000 steps or more your stress averages \($0), against \($1) on quieter days."
        })
        for habit in Journal.habits {
            let answered = stressRows.filter { store.journalAnswered($0.0) }
            let rows = answered.map { (store.hasHabit(habit, on: $0.0), $0.1) }
            out.append(Self.compare(rows) { "On days with \(habit.lowercased()) your stress averages \($0), against \($1) otherwise." })
        }
        stress = out.compactMap { $0 }.sorted { $0.size > $1.size }

        // Energy check-in (shown as a score out of 100), against the same day.
        out = []
        out.append(Self.compare(energyRows.compactMap { r in shortNight(r.0).map { ($0, r.1) } }) {
            "After nights under 6h 30m you rate your energy \($0) out of 100, against \($1) after longer nights."
        })
        out.append(Self.compare(energyRows.filter { logged($0.0) }.map { (hydrated($0.0), $0.1) }) {
            "On days you reach 80% of your water goal you rate your energy \($0), against \($1) otherwise."
        })
        out.append(Self.compare(energyRows.map { (trained($0.0), $0.1) }) {
            "On training days you rate your energy \($0), against \($1) on rest days."
        })
        out.append(Self.compare(energyRows.map { (store.napMinutes(on: $0.0) > 0, $0.1) }) {
            "On days with a nap you rate your energy \($0), against \($1) without one."
        })
        for habit in Journal.habits {
            let answered = energyRows.filter { store.journalAnswered($0.0) }
            let rows = answered.map { (store.hasHabit(habit, on: $0.0), $0.1) }
            out.append(Self.compare(rows) { "On days with \(habit.lowercased()) you rate your energy \($0) out of 100, against \($1) otherwise." })
        }
        energy = out.compactMap { $0 }.sorted { $0.size > $1.size }
    }
}
