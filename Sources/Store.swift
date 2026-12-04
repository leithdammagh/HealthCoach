import Foundation

/// All data lives in one JSON file in the app's Documents folder (offline-first).
final class Store: ObservableObject {
    static let shared = Store()

    @Published var drinks: [DrinkEntry] = [] { didSet { save() } }
    @Published var workouts: [Workout] = [] { didSet { save() } }
    @Published var creatine: [Date] = [] { didSet { save() } }
    @Published var settings = AppSettings() { didSet { save() } }
    @Published var naps: [Nap] = [] { didSet { save() } }
    @Published var checkins: [String: CheckIn] = [:] { didSet { save() } }
    @Published var actionsDone: [String: [String]] = [:] { didSet { save() } }
    @Published var habits: [String: [String]] = [:] { didSet { save() } }
    @Published var weights: [String: Double] = [:] { didSet { save() } }
    @Published var routines: [Routine] = [] { didSet { save() } }

    private struct Snapshot: Codable {
        var drinks: [DrinkEntry]
        var workouts: [Workout]
        var creatine: [Date]
        var settings: AppSettings
        var naps: [Nap]?
        var checkins: [String: CheckIn]?
        var actionsDone: [String: [String]]?
        var habits: [String: [String]]?
        var weights: [String: Double]?
        var routines: [Routine]?
    }

    var fileURL: URL {
        FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("healthcoach.json")
    }

    private var loading = false

    private init() { load() }

    /// Reads the saved file; also used after restoring a backup.
    func load() {
        loading = true
        defer { loading = false }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        if let data = try? Data(contentsOf: fileURL),
           let snap = try? decoder.decode(Snapshot.self, from: data) {
            drinks = snap.drinks
            workouts = snap.workouts
            creatine = snap.creatine
            settings = snap.settings
            naps = snap.naps ?? []
            checkins = snap.checkins ?? [:]
            actionsDone = snap.actionsDone ?? [:]
            habits = snap.habits ?? [:]
            weights = snap.weights ?? [:]
            routines = snap.routines ?? []
        }
    }

    private func save() {
        if loading { return }
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.prettyPrinted]
        let snap = Snapshot(drinks: drinks, workouts: workouts, creatine: creatine, settings: settings, naps: naps, checkins: checkins, actionsDone: actionsDone,
                            habits: habits, weights: weights, routines: routines)
        if let data = try? encoder.encode(snap) {
            try? data.write(to: fileURL, options: .atomic)
        }
        Notifier.shared.reschedule()
    }

    // MARK: Mutations

    func addDrink(kind: DrinkKind, ml: Int, caffeineMg: Int = 0, date: Date = Date()) {
        drinks.append(DrinkEntry(date: date, kind: kind, ml: ml, caffeineMg: caffeineMg))
        drinks.sort { $0.date < $1.date }
    }

    func removeDrink(_ id: UUID) { drinks.removeAll { $0.id == id } }

    func addWorkout(_ w: Workout) {
        workouts.append(w)
        workouts.sort { $0.start > $1.start }
    }

    func removeWorkout(_ id: UUID) { workouts.removeAll { $0.id == id } }

    func markCreatineTaken(on day: Date = Date()) {
        if !creatineTaken(on: day) { creatine.append(day) }
    }

    func undoCreatine(on day: Date = Date()) { creatine.removeAll { $0.isSameDay(day) } }

    // MARK: Bottle and check-in

    /// Moves the bottle to a new level. Going down logs the water drunk; going up is a refill.
    func setBottle(level: Double) {
        let old = settings.bottleLevel
        if level < old, settings.bottleMl > 0 {
            addDrink(kind: .water, ml: Int(((old - level) * Double(settings.bottleMl)).rounded()))
        }
        settings.bottleLevel = level
    }

    /// Logs a fraction of a full bottle. Running past empty assumes it was refilled.
    func drinkBottle(fraction: Double) {
        guard settings.bottleMl > 0 else { return }
        addDrink(kind: .water, ml: Int((fraction * Double(settings.bottleMl)).rounded()))
        var level = settings.bottleLevel - fraction
        if level < -0.001 { level += 1 }
        settings.bottleLevel = max(0, level)
    }

    func checkIn(on day: Date = Date()) -> CheckIn { checkins[dayKey(day)] ?? CheckIn() }

    func setCheckIn(energy: Int? = nil, mood: Int? = nil) {
        var c = checkIn()
        if let energy { c.energy = energy }
        if let mood { c.mood = mood }
        checkins[dayKey(Date())] = c
    }

    // MARK: Journal and weight

    /// A day counts as answered once any habit, or "none", has been recorded for it.
    func journalAnswered(_ day: Date) -> Bool { habits[dayKey(day)] != nil }

    func hasHabit(_ habit: String, on day: Date) -> Bool { habits[dayKey(day)]?.contains(habit) ?? false }

    func toggleHabit(_ habit: String, on day: Date) {
        var list = habits[dayKey(day)] ?? []
        if let i = list.firstIndex(of: habit) { list.remove(at: i) } else { list.append(habit) }
        habits[dayKey(day)] = list
    }

    func setWeight(_ kg: Double, on day: Date = Date()) {
        weights[dayKey(day)] = kg
        settings.weightKg = kg
    }

    // MARK: Coach actions

    func isDone(_ actionID: String, on day: Date = Date()) -> Bool { actionsDone[dayKey(day)]?.contains(actionID) ?? false }

    func toggleDone(_ actionID: String) {
        var list = actionsDone[dayKey(Date())] ?? []
        if let i = list.firstIndex(of: actionID) { list.remove(at: i) } else { list.append(actionID) }
        actionsDone[dayKey(Date())] = list
    }

    /// Consecutive days, ending yesterday or today, with at least 3 actions ticked.
    var actionStreak: Int {
        var day = Date()
        if (actionsDone[dayKey(day)]?.count ?? 0) < 3 { day = day.addingDays(-1) }
        var count = 0
        while (actionsDone[dayKey(day)]?.count ?? 0) >= 3 {
            count += 1
            day = day.addingDays(-1)
        }
        return count
    }

    // MARK: Training

    var liveWorkout: Workout? { workouts.first { $0.live == true } }

    func startLive(_ sport: Sport, kind: String?) {
        guard liveWorkout == nil else { return }
        var w = Workout(sport: sport, start: Date(), durationMin: 0)
        w.kind = kind
        w.live = true
        addWorkout(w)
    }

    func endLive() -> UUID? {
        guard let i = workouts.firstIndex(where: { $0.live == true }) else { return nil }
        workouts[i].durationMin = max(1, Int(Date().timeIntervalSince(workouts[i].start) / 60))
        workouts[i].live = nil
        workouts[i].done = true
        return workouts[i].id
    }

    /// Best previous set for an exercise, by estimated one-rep maximum.
    func bestLift(_ name: String, before date: Date) -> Lift? {
        var best: Lift?
        for w in workouts where w.start < date {
            for lift in w.lifts ?? [] where lift.name.caseInsensitiveCompare(name) == .orderedSame {
                if best == nil || lift.oneRepMax > (best?.oneRepMax ?? 0) { best = lift }
            }
        }
        return best
    }

    // MARK: Naps

    var activeNap: Nap? { naps.first { $0.end == nil } }

    func startNap(plannedMin: Int) {
        guard activeNap == nil else { return }
        naps.append(Nap(start: Date(), plannedMin: plannedMin))
    }

    func endNap() {
        if let i = naps.firstIndex(where: { $0.end == nil }) { naps[i].end = Date() }
    }

    func addNap(start: Date, end: Date, detected: Bool) {
        naps.append(Nap(start: start, end: end, detected: detected))
        naps.sort { $0.start < $1.start }
    }

    func removeNap(_ id: UUID) { naps.removeAll { $0.id == id } }

    func naps(on day: Date) -> [Nap] { naps.filter { $0.start.isSameDay(day) } }

    func napMinutes(on day: Date) -> Int { naps(on: day).filter { $0.end != nil }.reduce(0) { $0 + $1.minutes } }

    // MARK: Hydration

    func drinks(on day: Date) -> [DrinkEntry] { drinks.filter { $0.date.isSameDay(day) } }

    func waterMl(on day: Date) -> Int {
        drinks(on: day).filter { $0.kind == .water }.reduce(0) { $0 + $1.ml }
    }

    func otherMl(on day: Date) -> Int {
        drinks(on: day).filter { $0.kind != .water }.reduce(0) { $0 + $1.ml }
    }

    /// Fluid that counts toward the goal: water, plus other non-alcoholic drinks if enabled.
    func hydrationMl(on day: Date) -> Int {
        let other = settings.countOtherDrinks
            ? drinks(on: day).filter { $0.kind != .water && $0.kind != .alcohol }.reduce(0) { $0 + $1.ml }
            : 0
        return waterMl(on: day) + other
    }

    func workouts(on day: Date) -> [Workout] { workouts.filter { $0.start.isSameDay(day) } }

    /// Base goal plus an ESTIMATED 500 ml per training hour when enabled.
    func goalMl(on day: Date) -> Int {
        guard settings.addForTraining else { return settings.waterGoalMl }
        let minutes = workouts(on: day).reduce(0) { $0 + $1.durationMin }
        return settings.waterGoalMl + Int((Double(minutes) / 60 * 500).rounded())
    }

    func wake(on day: Date) -> Date { day.at(minutes: settings.wakeMin) }

    func bedtime(on day: Date) -> Date {
        let bed = day.at(minutes: settings.bedMin)
        return settings.bedMin <= settings.wakeMin ? bed.addingDays(1) : bed
    }

    /// How much should be logged by `time` to stay on an even pace across the waking day.
    func paceTargetMl(at time: Date) -> Int {
        let wake = wake(on: time), bed = bedtime(on: time)
        let span = bed.timeIntervalSince(wake)
        guard span > 0 else { return goalMl(on: time) }
        let fraction = min(1, max(0, time.timeIntervalSince(wake) / span))
        return Int(Double(goalMl(on: time)) * fraction)
    }

    // MARK: Caffeine

    func caffeineMg(on day: Date) -> Int { drinks(on: day).reduce(0) { $0 + $1.caffeineMg } }

    /// ESTIMATE of caffeine still active, using simple exponential decay with the
    /// half-life from Settings. Real clearance differs a lot between people.
    func caffeineActive(at time: Date) -> Double {
        let halfLife = max(1, settings.caffeineHalfLifeH)
        return drinks.reduce(0) { total, d in
            let hours = time.timeIntervalSince(d.date) / 3600
            guard d.caffeineMg > 0, hours >= 0, hours < 48 else { return total }
            return total + Double(d.caffeineMg) * pow(0.5, hours / halfLife)
        }
    }

    func caffeineCutoff(on day: Date) -> Date {
        bedtime(on: day).addingTimeInterval(-Double(settings.caffeineCutoffH) * 3600)
    }

    // MARK: Creatine

    func creatineTaken(on day: Date) -> Bool { creatine.contains { $0.isSameDay(day) } }

    var creatineStreak: Int {
        var day = Date()
        if !creatineTaken(on: day) { day = day.addingDays(-1) }
        var count = 0
        while creatineTaken(on: day) {
            count += 1
            day = day.addingDays(-1)
        }
        return count
    }

    // MARK: Coach

    /// Rule-based recommendations from what you logged. Nothing here comes from
    /// the bracelet yet; those rules are added once its protocol is verified.
    func tips(now: Date = Date()) -> [Tip] {
        var tips: [Tip] = []
        let drunk = hydrationMl(on: now), goal = goalMl(on: now)
        let behind = paceTargetMl(at: now) - drunk

        if drunk >= goal {
            tips.append(Tip(symbol: "checkmark.seal.fill", title: "Hydration goal reached",
                            text: "You logged \(litres(drunk)) of \(litres(goal)) today."))
        } else if behind > 300 {
            tips.append(Tip(symbol: "drop.fill", title: "Behind your hydration pace",
                            text: "About \(behind) ml behind an even pace toward \(litres(goal)). A large glass now closes most of the gap.",
                            isEstimate: true))
        }

        if let next = workouts.filter({ !$0.done && $0.start > now }).min(by: { $0.start < $1.start }),
           next.start.timeIntervalSince(now) < 3 * 3600 {
            tips.append(Tip(symbol: next.sport.symbol, title: "\(next.sport.label) at \(next.start.timeText)",
                            text: "Drink about 500 ml in the 2 hours before, and have a carb snack around an hour before. Weigh yourself right before starting to estimate fluid loss.",
                            isEstimate: true))
        }

        if let last = workouts.filter({ $0.done && $0.start.isSameDay(now) }).first, let loss = last.fluidLossL, loss > 0.2 {
            tips.append(Tip(symbol: "scalemass.fill", title: "Replace training fluid",
                            text: String(format: "Estimated loss %.1f L. A common guideline is to drink 1.25 to 1.5 times that over the next few hours: %.1f to %.1f L.", loss, loss * 1.25, loss * 1.5),
                            isEstimate: true))
        }

        let caf = caffeineMg(on: now)
        if caf > settings.caffeineDailyLimitMg {
            tips.append(Tip(symbol: "exclamationmark.triangle.fill", title: "Above your caffeine limit",
                            text: "\(caf) mg logged today against your limit of \(settings.caffeineDailyLimitMg) mg."))
        }
        let atBed = caffeineActive(at: bedtime(on: now))
        if atBed > 50 {
            tips.append(Tip(symbol: "moon.zzz.fill", title: "Caffeine likely active at bedtime",
                            text: "About \(Int(atBed)) mg estimated still active at \(bedtime(on: now).timeText). Skipping further caffeine today protects your sleep.",
                            isEstimate: true))
        } else if caf > 0, now > caffeineCutoff(on: now) {
            tips.append(Tip(symbol: "cup.and.saucer", title: "Past your caffeine cutoff",
                            text: "Your cutoff is \(settings.caffeineCutoffH) h before bed. Water or decaf from here."))
        }

        if settings.creatineReminder, !creatineTaken(on: now) {
            tips.append(Tip(symbol: "pills.fill", title: "Creatine not logged today",
                            text: "Daily consistency matters more than the exact hour. Your dose is set to \(String(format: "%g", settings.creatineGrams)) g."))
        }
        return tips
    }
}
