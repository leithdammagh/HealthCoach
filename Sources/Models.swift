import Foundation

// MARK: - Drinks

enum DrinkKind: String, Codable, CaseIterable, Identifiable {
    case water, coffee, tea, energyDrink, soda, juice, milk, sportsDrink, alcohol, other
    var id: String { rawValue }

    var label: String {
        switch self {
        case .water: return "Water"
        case .coffee: return "Coffee"
        case .tea: return "Tea"
        case .energyDrink: return "Energy drink"
        case .soda: return "Soda"
        case .juice: return "Juice"
        case .milk: return "Milk"
        case .sportsDrink: return "Sports drink"
        case .alcohol: return "Alcohol"
        case .other: return "Other"
        }
    }

    var symbol: String {
        switch self {
        case .water: return "drop.fill"
        case .coffee: return "cup.and.saucer.fill"
        case .tea: return "leaf.fill"
        case .energyDrink: return "bolt.fill"
        case .alcohol: return "wineglass.fill"
        case .sportsDrink: return "figure.run"
        default: return "mug.fill"
        }
    }
}

struct DrinkEntry: Codable, Identifiable {
    var id = UUID()
    var date: Date
    var kind: DrinkKind
    var ml: Int
    var caffeineMg: Int
}

/// Typical caffeine contents. Real values vary by brand and preparation, so
/// every preset is an estimate and can be edited before logging.
struct CaffeinePreset: Identifiable {
    let id = UUID()
    let name: String
    let kind: DrinkKind
    let ml: Int
    let mg: Int

    static let all: [CaffeinePreset] = [
        .init(name: "Espresso", kind: .coffee, ml: 30, mg: 63),
        .init(name: "Double espresso", kind: .coffee, ml: 60, mg: 126),
        .init(name: "Filter coffee", kind: .coffee, ml: 240, mg: 95),
        .init(name: "Instant coffee", kind: .coffee, ml: 240, mg: 60),
        .init(name: "Cappuccino / latte", kind: .coffee, ml: 250, mg: 63),
        .init(name: "Black tea", kind: .tea, ml: 240, mg: 47),
        .init(name: "Green tea", kind: .tea, ml: 240, mg: 28),
        .init(name: "Energy drink 250 ml", kind: .energyDrink, ml: 250, mg: 80),
        .init(name: "Cola 330 ml", kind: .soda, ml: 330, mg: 34),
        .init(name: "Pre-workout", kind: .other, ml: 300, mg: 200),
    ]
}

// MARK: - Training

enum Sport: String, Codable, CaseIterable, Identifiable {
    case football, gym, padel, running, walking
    var id: String { rawValue }
    var label: String { rawValue.capitalized }
    var symbol: String {
        switch self {
        case .football: return "soccerball"
        case .gym: return "dumbbell.fill"
        case .padel: return "tennis.racket"
        case .running: return "figure.run"
        case .walking: return "figure.walk"
        }
    }
    /// Sports where a pre-session carb reminder is sent regardless of duration.
    var isEndurance: Bool { self == .football || self == .running || self == .padel }

    /// Sessions saved under a sport that no longer exists load as gym instead of failing.
    init(from decoder: Decoder) throws {
        let raw = try decoder.singleValueContainer().decode(String.self)
        self = Sport(rawValue: raw) ?? .gym
    }
}

struct CheckIn: Codable {
    var energy = 0   // 1 to 5, 0 = not answered
    var mood = 0
}

struct GymSet: Codable, Identifiable {
    var id = UUID()
    var kg: Double
    var reps: Int
    var oneRepMax: Double { reps <= 1 ? kg : kg * (1 + Double(reps) / 30) }
}

struct Routine: Codable, Identifiable {
    var id = UUID()
    var name: String
    var focus: [String]
    var exercises: [String]
}

/// kg and reps hold the best set; setList holds every set when logged one by one.
struct Lift: Codable, Identifiable {
    var id = UUID()
    var name: String
    var kg: Double
    var reps: Int
    var sets: Int
    var setList: [GymSet]?

    /// ESTIMATE of the one-rep maximum (Epley formula).
    var oneRepMax: Double { reps <= 1 ? kg : kg * (1 + Double(reps) / 30) }
}

/// New fields are optional so sessions saved by older versions still load.
struct Workout: Codable, Identifiable {
    var id = UUID()
    var sport: Sport
    var start: Date
    var durationMin: Int
    var preKg: Double?
    var postKg: Double?
    var fluidMl: Int = 0
    var done = false
    var kind: String?          // "Training", "Match", "Friendly game"
    var focus: [String]?       // muscle groups or skills worked on
    var lifts: [Lift]?
    var result: String?        // e.g. "6-4 6-3"
    var won: Bool?
    var effort: Int?           // 1 to 10, how hard it felt
    var energy: Int?           // 1 to 5, how you felt during it
    var live: Bool?            // started with the Start button and still running

    var end: Date { start.addingTimeInterval(Double(durationMin) * 60) }

    /// ESTIMATE. Weight lost plus fluid drunk during the session, in litres.
    /// Ignores urine, food and clothing weight, so treat it as a rough figure.
    var fluidLossL: Double? {
        guard let pre = preKg, let post = postKg else { return nil }
        return max(0, pre - post + Double(fluidMl) / 1000)
    }

    /// ESTIMATE, litres per hour.
    var sweatRateLPerH: Double? {
        guard let loss = fluidLossL, durationMin > 0 else { return nil }
        return loss / (Double(durationMin) / 60)
    }
}

struct Nap: Codable, Identifiable {
    var id = UUID()
    var start: Date
    var end: Date?
    var plannedMin = 0
    var detected = false

    var minutes: Int { max(0, Int((end ?? Date()).timeIntervalSince(start) / 60)) }
}

// MARK: - Settings

struct AppSettings: Codable {
    var waterGoalMl = 2500
    var countOtherDrinks = true
    var addForTraining = true
    var waterReminders = true
    var reminderIntervalMin = 90
    var wakeMin = 8 * 60
    var bedMin = 23 * 60
    var creatineReminder = true
    var creatineMin = 10 * 60
    var creatineGrams = 5.0
    var carbReminders = true
    var caffeineReminders = true
    var caffeineHalfLifeH = 5.0
    var caffeineCutoffH = 8
    var caffeineDailyLimitMg = 400
    // Profile (0 means not set yet)
    var name = "Leith"
    var weightKg = 0.0
    var heightCm = 0.0
    var age = 0
    var stepGoal = 10000
    // Bottle (0 ml means not set). Level runs from 1 (full) to 0 (empty).
    var bottleMl = 0
    var bottleLevel = 1.0
    // Padel (level on the common 1 to 7 scale; 0 means not set)
    var padelLevel = 3.0
    var padelFocus = ["Smash", "Tactics and positioning", "Consistency"]
    var padelSide = "Right"

    init() {}

    /// Tolerant decoding so that adding a setting never wipes saved data.
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        func int(_ k: CodingKeys, _ d: Int) -> Int { (try? c.decodeIfPresent(Int.self, forKey: k)) ?? d }
        func dbl(_ k: CodingKeys, _ d: Double) -> Double { (try? c.decodeIfPresent(Double.self, forKey: k)) ?? d }
        func flag(_ k: CodingKeys, _ d: Bool) -> Bool { (try? c.decodeIfPresent(Bool.self, forKey: k)) ?? d }
        waterGoalMl = int(.waterGoalMl, 2500)
        countOtherDrinks = flag(.countOtherDrinks, true)
        addForTraining = flag(.addForTraining, true)
        waterReminders = flag(.waterReminders, true)
        reminderIntervalMin = int(.reminderIntervalMin, 90)
        wakeMin = int(.wakeMin, 480)
        bedMin = int(.bedMin, 1380)
        creatineReminder = flag(.creatineReminder, true)
        creatineMin = int(.creatineMin, 600)
        creatineGrams = dbl(.creatineGrams, 5)
        carbReminders = flag(.carbReminders, true)
        caffeineReminders = flag(.caffeineReminders, true)
        caffeineHalfLifeH = dbl(.caffeineHalfLifeH, 5)
        caffeineCutoffH = int(.caffeineCutoffH, 8)
        caffeineDailyLimitMg = int(.caffeineDailyLimitMg, 400)
        name = (try? c.decodeIfPresent(String.self, forKey: .name)) ?? "Leith"
        weightKg = dbl(.weightKg, 0)
        heightCm = dbl(.heightCm, 0)
        age = int(.age, 0)
        stepGoal = int(.stepGoal, 10000)
        bottleMl = int(.bottleMl, 0)
        bottleLevel = dbl(.bottleLevel, 1)
        padelLevel = dbl(.padelLevel, 3)
        padelFocus = (try? c.decodeIfPresent([String].self, forKey: .padelFocus)) ?? ["Smash", "Tactics and positioning", "Consistency"]
        padelSide = (try? c.decodeIfPresent(String.self, forKey: .padelSide)) ?? "Right"
    }
}

struct Tip: Identifiable {
    let id = UUID()
    let symbol: String
    let title: String
    let text: String
    var isEstimate = false
}

// MARK: - Date helpers

extension Date {
    var dayStart: Date { Calendar.current.startOfDay(for: self) }
    func isSameDay(_ other: Date) -> Bool { Calendar.current.isDate(self, inSameDayAs: other) }
    func addingDays(_ n: Int) -> Date { Calendar.current.date(byAdding: .day, value: n, to: self) ?? self }
    /// This day at the given minutes after midnight.
    func at(minutes: Int) -> Date { dayStart.addingTimeInterval(Double(minutes) * 60) }
    var timeText: String { formatted(date: .omitted, time: .shortened) }
}

func dayKey(_ date: Date) -> String {
    let c = Calendar.current.dateComponents([.year, .month, .day], from: date)
    return String(format: "%04d-%02d-%02d", c.year ?? 0, c.month ?? 0, c.day ?? 0)
}

func litres(_ ml: Int) -> String { String(format: "%.2f L", Double(ml) / 1000) }
