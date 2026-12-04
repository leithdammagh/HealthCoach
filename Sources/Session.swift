import Foundation

/// What the bracelet, the phone and your logs say about one finished session.
struct SessionReport {
    var avgHR: Int?
    var maxHR: Int?
    var readings = 0
    var load: Int?              // CALCULATED: minutes weighted by heart-rate zone
    var loadLabel = ""
    var steps = 0
    var bandKm = 0.0
    var gpsKm = 0.0
    var paceMinPerKm: Double?
    var typical: String?
    var factors: [String] = []
    var improve: [String] = []
    var score: Int?

    static func load(for w: Workout, band: BandData, age: Int) -> (avg: Int, max: Int, count: Int, load: Int)? {
        let lo = Int(w.start.timeIntervalSince1970) - 150, hi = Int(w.end.timeIntervalSince1970) + 150
        let v = band.hr.filter { $0.key >= lo && $0.key <= hi }.map { $0.value }
        guard !v.isEmpty else { return nil }
        let maxHR = Double(age > 0 ? 220 - age : 195)
        var load = 0.0
        for bpm in v {
            let r = Double(bpm) / maxHR
            let weight = r < 0.5 ? 0.5 : r < 0.6 ? 1 : r < 0.7 ? 2 : r < 0.8 ? 3 : r < 0.9 ? 4 : 5
            load += weight * Double(max(1, w.durationMin)) / Double(v.count)
        }
        return (v.reduce(0, +) / v.count, v.max() ?? 0, v.count, Int(load.rounded()))
    }

    init(_ w: Workout, store: Store, band: BandData, tracker: LocationTracker) {
        let age = store.settings.age
        if let h = Self.load(for: w, band: band, age: age) {
            avgHR = h.avg; maxHR = h.max; readings = h.count; load = h.load
            let perMin = Double(h.load) / Double(max(1, w.durationMin))
            loadLabel = perMin < 1.5 ? "Light" : perMin < 2.5 ? "Moderate" : perMin < 3.5 ? "Hard" : "Very hard"
        }

        // Steps and distance from the bracelet's 15-minute slots that overlap the session.
        let lo = Int(w.start.timeIntervalSince1970) - 900, hi = Int(w.end.timeIntervalSince1970)
        for (key, slot) in band.steps where key > lo && key < hi {
            steps += slot.steps
            bandKm += Double(slot.dist) / 1000
        }

        // GPS distance recorded during the session.
        var metres = 0.0
        let pts = tracker.points.filter { $0.t >= w.start.timeIntervalSince1970 && $0.t <= w.end.timeIntervalSince1970 }
        if pts.count > 1 {
            for i in 1..<pts.count where pts[i].t - pts[i - 1].t <= 120 {
                let dLat = (pts[i].lat - pts[i - 1].lat) * 111_320
                let dLon = (pts[i].lon - pts[i - 1].lon) * 111_320 * cos(pts[i].lat * .pi / 180)
                metres += (dLat * dLat + dLon * dLon).squareRoot()
            }
        }
        gpsKm = metres / 1000
        if gpsKm > 0.2, w.durationMin > 0 { paceMinPerKm = Double(w.durationMin) / gpsKm }

        // Against your own earlier sessions of the same sport.
        let earlier = store.workouts.filter { $0.sport == w.sport && $0.done && $0.start < w.start }
            .compactMap { Self.load(for: $0, band: band, age: age)?.load }
        if let mine = load, earlier.count >= 3 {
            let avg = earlier.reduce(0, +) / earlier.count
            let diff = avg > 0 ? (mine - avg) * 100 / avg : 0
            typical = diff > 15 ? "\(diff)% harder than your usual \(w.sport.label.lowercased()) session"
                    : diff < -15 ? "\(-diff)% lighter than your usual \(w.sport.label.lowercased()) session"
                    : "About the same as your usual \(w.sport.label.lowercased()) session"
        }

        // What probably shaped your energy, from the hours before.
        if let n = band.night(endingOn: w.start) {
            if n.asleepMinutes < 390 { factors.append("Short sleep the night before: \(hoursText(n.asleepMinutes)).") }
            else { factors.append("Sleep was adequate: \(hoursText(n.asleepMinutes)).") }
        }
        let before = store.drinks.filter { $0.date.isSameDay(w.start) && $0.date <= w.start && $0.kind != .alcohol }.reduce(0) { $0 + $1.ml }
        let expected = store.paceTargetMl(at: w.start)
        if expected > 0 {
            if before * 10 < expected * 7 { factors.append("You started under-hydrated: \(before) ml logged against about \(expected) ml expected by then.") }
            else { factors.append("Hydration before the session was on track (\(before) ml).") }
        }
        let caf = store.drinks.filter { $0.caffeineMg > 0 && $0.date <= w.start && w.start.timeIntervalSince($0.date) < 3 * 3600 }.reduce(0) { $0 + $1.caffeineMg }
        if caf > 0 { factors.append("\(caf) mg of caffeine in the 3 hours before.") }
        if let r = band.readiness(on: w.start) { factors.append("Readiness that morning: \(r.score)%.") }
        if let rhr = band.restingHR(on: w.start), let base = band.baseline(before: w.start, band.restingHR), Double(rhr) > base.value + 5 {
            factors.append("Resting heart rate was above your usual, a sign you were not fully recovered.")
        }

        // What to do better next time.
        if let n = band.night(endingOn: w.start), n.asleepMinutes < 390 { improve.append("Get at least 7 hours the night before a session; it is the biggest single lever for energy.") }
        if expected > 0, before * 10 < expected * 7 { improve.append("Drink about 500 ml in the 2 hours before you start.") }
        if let e = w.energy, e <= 2 { improve.append("Energy was low: eat carbs 60 to 90 minutes before, and consider a coffee 45 minutes before if it is early enough for your sleep.") }
        if let loss = w.fluidLossL, loss > 1 { improve.append(String(format: "You lost about %.1f L. Drink during the session, not only after.", loss)) }
        if w.sport == .padel { improve.append(contentsOf: Padel.nextSteps(level: store.settings.padelLevel, focus: store.settings.padelFocus).prefix(2)) }
        if improve.isEmpty { improve.append("Preparation looked good. Repeat the same routine before your next session.") }

        // Session score: how you felt, plus how the load compares with your usual.
        var parts: [Double] = []
        if let e = w.energy { parts.append(Double(e) * 20) }
        if let mine = load, earlier.count >= 3 {
            let avg = Double(earlier.reduce(0, +)) / Double(earlier.count)
            if avg > 0 { parts.append(min(100, Double(mine) / avg * 75)) }
        }
        if let won = w.won, w.kind != "Training" { parts.append(won ? 100 : 55) }
        if !parts.isEmpty { score = Int((parts.reduce(0, +) / Double(parts.count)).rounded()) }
    }
}

/// Padel coaching content: what to work on at each level, and how to tell a
/// session worked. General coaching guidance, not an assessment of your game.
enum Padel {
    static let areas = ["Serve and return", "Volley", "Bandeja and vibora", "Smash", "Lob", "Back-wall play",
                        "Tactics and positioning", "Consistency", "Footwork"]

    static func levelName(_ level: Double) -> String {
        level < 2.5 ? "Beginner" : level < 3.5 ? "Lower intermediate" : level < 4.5 ? "Intermediate" : level < 5.5 ? "Advanced" : "Competition"
    }

    static func drill(_ area: String, level: Double) -> (work: String, success: String) {
        let advanced = level >= 4
        switch area {
        case "Smash":
            return (advanced ? "Smash for the 3-metre side exit and the return to your own side, fed from lobs of varying depth."
                             : "Flat smash from the service line on easy lobs, aiming deep at the back glass. Only smash balls in front of you; play a bandeja on the rest.",
                    advanced ? "6 of 10 smashes leave the court or come back to your side." : "7 of 10 smashes land in and bounce high off the back glass, with no net errors.")
        case "Tactics and positioning":
            return ("Play points where you may only win at the net: lob to take the net, move up together with your partner, and recover to the back as a pair when lobbed. On the right side, build the point and feed your partner's forehand.",
                    "In a practice set, you and your partner hold the net for most rallies and you are never caught in no man's land between the service line and the net.")
        case "Consistency":
            return ("Cross-court rallies from the back with a target of 20 balls without an error, then the same with volleys at three-quarter pace.",
                    "Two rallies of 20 or more in the session, and under 5 unforced errors per set in the practice game.")
        case "Bandeja and vibora":
            return ("Bandeja to the cross-court corner from fed lobs, keeping the net; add the vibora down the side wall once 7 of 10 bandejas land deep.",
                    "7 of 10 land past the service line and you are back at the net before the next ball.")
        case "Volley":
            return ("Volley-to-volley with a partner, then deep volleys to the corners from fed balls; keep the racket in front and the swing short.",
                    "8 of 10 volleys land in the back third.")
        case "Lob":
            return ("Lobs from the back off the glass, aiming over the opponent's backhand shoulder to the corner.",
                    "7 of 10 lobs push the net player behind the service line.")
        case "Back-wall play":
            return ("Fed balls off the back glass: turn, let the ball pass, and play it after the rebound with a low compact swing.",
                    "8 of 10 rebounds returned cross-court over the net.")
        case "Serve and return":
            return ("Serves to the side glass with a first-volley follow-up; returns low to the server's feet or lobbed deep.",
                    "8 of 10 first serves in to the glass side, and 7 of 10 returns keep the server from an easy volley.")
        default:
            return ("Split-step on every opponent contact and side-steps to the ball, in 30-second bursts with 30 seconds of rest.",
                    "You are set and balanced before contact on most balls of a rally.")
        }
    }

    static func nextSteps(level: Double, focus: [String]) -> [String] {
        focus.map { area in "Padel, \(area.lowercased()): \(drill(area, level: level).work)" }
    }
}

enum Gym {
    static let groups = ["Chest", "Back", "Shoulders", "Biceps", "Triceps", "Legs", "Glutes", "Core"]

    static let exercises: [String: [String]] = [
        "Chest": ["Bench press", "Incline dumbbell press", "Chest fly", "Push-up"],
        "Back": ["Pull-up", "Lat pulldown", "Barbell row", "Seated cable row", "Deadlift"],
        "Shoulders": ["Overhead press", "Lateral raise", "Face pull"],
        "Biceps": ["Barbell curl", "Dumbbell curl", "Hammer curl"],
        "Triceps": ["Triceps pushdown", "Skull crusher", "Dips"],
        "Legs": ["Squat", "Leg press", "Romanian deadlift", "Leg curl", "Leg extension", "Calf raise"],
        "Glutes": ["Hip thrust", "Bulgarian split squat"],
        "Core": ["Plank", "Cable crunch", "Hanging leg raise"],
    ]

    /// Double progression: add reps up to 12, then add weight and drop back to 8.
    static func suggestion(from last: Lift) -> String {
        if last.kg <= 0 { return "Last time: \(last.sets) × \(last.reps). Try one more rep per set." }
        if last.reps >= 12 {
            return String(format: "Last time %g kg × %d. You reached 12 reps, so move to %g kg × 8.", last.kg, last.reps, last.kg + 2.5)
        }
        return String(format: "Last time %g kg × %d × %d sets. Aim for %g kg × %d today.", last.kg, last.reps, last.sets, last.kg, last.reps + 1)
    }
}
