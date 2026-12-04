import Foundation

/// Personal daily targets worked out from the profile, the logs and the bracelet.
/// These are general wellness guidelines applied to your numbers, not medical advice.
struct Plan {
    var hasWeight: Bool
    var waterMl: Int
    var waterNote: String
    var caffeineMaxMg: Int
    var caffeineDoseMg: Int
    var caffeineNote: String
    var lastCoffee: Date?
    var lastCoffeeNote: String
    var creatineG: Double
    var creatineNote: String
    var bedtime: Date
    var bedtimeLearned: Bool
    var sleepNote: String

    init(store: Store, band: BandData, now: Date = Date()) {
        let s = store.settings
        let kg = s.weightKg
        hasWeight = kg > 0

        // Water: 33 ml per kg of body weight, plus 500 ml per training hour.
        let trainingMin = store.workouts(on: now).reduce(0) { $0 + $1.durationMin }
        let extra = Int((Double(trainingMin) / 60 * 500).rounded())
        if kg > 0 {
            let base = Int((kg * 33 / 50).rounded()) * 50
            waterMl = base + extra
            waterNote = "\(base) ml from your weight (33 ml per kg)" + (extra > 0 ? " plus \(extra) ml for today's \(trainingMin) min of training" : "")
        } else {
            waterMl = s.waterGoalMl + extra
            waterNote = "Your manual goal. Add your weight in the profile for a personal figure."
        }

        // Caffeine: up to 400 mg a day or 5.7 mg per kg, single doses up to 3 mg per kg.
        if kg > 0 {
            caffeineMaxMg = min(400, Int((kg * 5.7 / 10).rounded()) * 10)
            caffeineDoseMg = min(200, Int((kg * 3 / 10).rounded()) * 10)
            caffeineNote = "Daily ceiling of 5.7 mg per kg (never above 400 mg), single doses up to 3 mg per kg."
        } else {
            caffeineMaxMg = 400
            caffeineDoseMg = 200
            caffeineNote = "General adult ceiling. Add your weight for a personal figure."
        }

        // Bedtime: learned from the bracelet once it has 3 nights, otherwise the setting.
        let recent = band.nights.suffix(7).filter { $0.inBedMinutes >= 180 }
        if recent.count >= 3 {
            let cal = Calendar.current
            // Measure from noon so times either side of midnight average correctly.
            let offsets = recent.map { n -> Int in
                let c = cal.dateComponents([.hour, .minute], from: n.start)
                return (((c.hour ?? 0) * 60 + (c.minute ?? 0)) - 720 + 1440) % 1440
            }
            let avg = offsets.reduce(0, +) / offsets.count
            bedtime = now.dayStart.addingTimeInterval(Double(avg + 720) * 60)
            bedtimeLearned = true
        } else {
            bedtime = store.bedtime(on: now)
            bedtimeLearned = false
        }
        if bedtime < now.dayStart.addingTimeInterval(12 * 3600) { bedtime = bedtime.addingDays(1) }
        let bed = bedtime

        // Latest coffee: keep estimated active caffeine at bedtime under 50 mg, and
        // never closer than 6 hours to bed whatever the model says.
        let h = max(1, s.caffeineHalfLifeH)
        let already = store.drinks.reduce(0.0) { total, d in
            let hours = bed.timeIntervalSince(d.date) / 3600
            guard d.caffeineMg > 0, hours >= 0, hours < 48 else { return total }
            return total + Double(d.caffeineMg) * pow(0.5, hours / h)
        }
        let room = 50 - already
        let cup = 95.0
        if store.caffeineMg(on: now) >= caffeineMaxMg {
            lastCoffee = nil
            lastCoffeeNote = "You have reached today's ceiling of \(caffeineMaxMg) mg."
        } else if room <= 5 {
            lastCoffee = nil
            lastCoffeeNote = "What you already logged leaves about \(Int(already)) mg active at bedtime, so no more caffeine today."
        } else {
            let hoursBefore = max(6, cup <= room ? 0 : h * log2(cup / room))
            lastCoffee = bed.addingTimeInterval(-hoursBefore * 3600)
            lastCoffeeNote = "For one more regular coffee (95 mg), with a \(String(format: "%g", h)) h half-life and bedtime at \(bed.timeText)."
        }

        // Creatine: 0.05 g per kg, kept within the standard 3 to 5 g maintenance range.
        if kg > 0 {
            creatineG = min(5, max(3, (kg * 0.05 * 2).rounded() / 2))
            creatineNote = "0.05 g per kg, within the usual 3 to 5 g daily range. Take it every day; timing matters little."
        } else {
            creatineG = s.creatineGrams
            creatineNote = "Your manual dose. The usual maintenance range is 3 to 5 g a day."
        }

        sleepNote = bedtimeLearned
            ? "Your usual bedtime over the last \(recent.count) nights recorded by the bracelet."
            : "From your settings. The bracelet's own average takes over after 3 recorded nights."
    }
}
