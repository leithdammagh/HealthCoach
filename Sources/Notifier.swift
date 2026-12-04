import Foundation
import UserNotifications

/// Schedules local notifications from logged data. iOS delivers these even when
/// the app is closed, but their text is fixed at scheduling time, so the whole
/// schedule is rebuilt after each log entry, snooze or settings change.
final class Notifier: NSObject, UNUserNotificationCenterDelegate {
    static let shared = Notifier()
    private let center = UNUserNotificationCenter.current()
    private let defaults = UserDefaults.standard
    private var pending = false

    func setup() {
        center.delegate = self
        registerCategories()
    }

    private func registerCategories() {
        let bottle = Store.shared.settings.bottleMl > 0
        let w1 = UNNotificationAction(identifier: "W250", title: bottle ? "I drank a quarter bottle" : "I drank 250 ml", options: [])
        let w2 = UNNotificationAction(identifier: "W500", title: bottle ? "I drank half a bottle" : "I drank 500 ml", options: [])
        let wLater = UNNotificationAction(identifier: "WLATER", title: "Not now, remind me in 45 min", options: [])
        let taken = UNNotificationAction(identifier: "TAKEN", title: "Taken", options: [])
        let cLater = UNNotificationAction(identifier: "CLATER", title: "Not yet, remind me in 1 hour", options: [])
        let lLater = UNNotificationAction(identifier: "LLATER", title: "Remind me in 1 hour", options: [])
        center.setNotificationCategories([
            UNNotificationCategory(identifier: "LOG", actions: [lLater], intentIdentifiers: [], options: []),
            UNNotificationCategory(identifier: "WATER", actions: [w1, w2, wLater], intentIdentifiers: [], options: []),
            UNNotificationCategory(identifier: "CREATINE", actions: [taken, cLater], intentIdentifiers: [], options: []),
        ])
    }

    func requestPermission() {
        center.requestAuthorization(options: [.alert, .sound, .badge]) { _, _ in
            DispatchQueue.main.async { self.reschedule() }
        }
    }

    /// Coalesces bursts of changes into one rebuild.
    func reschedule() {
        guard !pending else { return }
        pending = true
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) {
            self.pending = false
            self.rebuild()
        }
    }

    private func snooze(_ key: String) -> Date? {
        let t = defaults.double(forKey: key)
        return t > Date().timeIntervalSince1970 ? Date(timeIntervalSince1970: t) : nil
    }

    private func rebuild() {
        registerCategories()
        let store = Store.shared
        let s = store.settings
        let now = Date()
        var items: [(Date, String, String, String?)] = []  // fire date, title, body, category
        let portion = s.bottleMl > 0 ? max(100, s.bottleMl / 4) : 250
        let portionText = s.bottleMl > 0 ? "a quarter of your bottle (about \(portion) ml)" : "a glass (about \(portion) ml)"

        // Water: the amount still to drink, split into portions spread evenly up to
        // 90 minutes before bed. Every log or snooze reshapes the rest of the day.
        if s.waterReminders {
            for offset in 0...1 {
                let day = now.addingDays(offset)
                let goal = store.goalMl(on: day)
                let drunk = offset == 0 ? store.hydrationMl(on: day) : 0
                let remaining = goal - drunk
                guard remaining > 0 else { continue }
                let end = store.bedtime(on: day).addingTimeInterval(-90 * 60)
                var first = store.wake(on: day).addingTimeInterval(15 * 60)
                if offset == 0 {
                    let last = store.drinks(on: day).last?.date ?? now.addingTimeInterval(-3600)
                    first = max(first, now.addingTimeInterval(60), last.addingTimeInterval(30 * 60))
                    if let z = snooze("waterSnooze") { first = max(first, z) }
                }
                guard end > first else { continue }
                let count = min(12, Int((Double(remaining) / Double(portion)).rounded(.up)))
                let gap = max(30 * 60, end.timeIntervalSince(first) / Double(count))
                for k in 0..<count {
                    let t = first.addingTimeInterval(gap * Double(k))
                    guard t <= end else { break }
                    let left = remaining - k * portion
                    items.append((t, "Time to drink",
                                  "Drink \(portionText) now. \(max(0, left)) ml still to go to reach \(goal) ml today.", "WATER"))
                }
            }
        }

        // Training: hydration and carbs before, recovery after.
        for w in store.workouts where !w.done && w.end > now {
            items.append((w.start.addingTimeInterval(-120 * 60), "\(w.sport.label) in 2 hours",
                          "Drink about 500 ml between now and the start (general guideline).", "WATER"))
            if s.carbReminders, w.sport.isEndurance || w.durationMin >= 60 {
                items.append((w.start.addingTimeInterval(-60 * 60), "Fuel up for \(w.sport.label.lowercased())",
                              "A carb snack now (banana, dates, toast with honey) has time to digest. This is a timing guideline, not a blood-sugar reading.", nil))
            }
            items.append((w.end.addingTimeInterval(5 * 60), "\(w.sport.label) done?",
                          "Open the app to end the session and see your report. Start rehydrating; carbs plus protein within the hour support recovery.", "WATER"))
        }

        // Creatine: daily, moved to after training on workout days; "Not yet" snoozes an hour.
        if s.creatineReminder {
            if !store.creatineTaken(on: now), let z = snooze("creatineSnooze") {
                items.append((z, "Creatine reminder", "Take your \(String(format: "%g", s.creatineGrams)) g with a glass of water.", "CREATINE"))
            }
            for offset in 0...6 {
                let day = now.addingDays(offset)
                if store.creatineTaken(on: day) { continue }
                var t = day.at(minutes: s.creatineMin)
                if let w = store.workouts(on: day).filter({ $0.durationMin > 0 }).max(by: { $0.end < $1.end }) {
                    t = w.end.addingTimeInterval(10 * 60)
                }
                if offset == 0, let z = snooze("creatineSnooze"), t < z { continue }
                items.append((t, "Time for your creatine", "Take your \(String(format: "%g", s.creatineGrams)) g with a glass of water, then tap Taken.", "CREATINE"))
            }
        }

        // Caffeine cutoff, and an evening nudge to log anything forgotten.
        if s.caffeineReminders {
            for offset in 0...2 {
                let day = now.addingDays(offset)
                let body = offset == 0
                    ? "About \(Int(store.caffeineActive(at: store.caffeineCutoff(on: day)))) mg estimated still active. Bedtime is in \(s.caffeineCutoffH) hours, so switch to water or decaf."
                    : "Bedtime is in \(s.caffeineCutoffH) hours. Switch to water or decaf."
                items.append((store.caffeineCutoff(on: day), "Caffeine cutoff", body, nil))
                items.append((store.bedtime(on: day).addingTimeInterval(-2 * 3600), "Anything to log?",
                              "Coffees, water or training you have not entered yet? Add them with the time you had them so tonight's sleep analysis is right.", "LOG"))
            }
        }

        if let z = snooze("logSnooze") {
            items.append((z, "Anything to log?", "Coffees, water or training you have not entered yet? Add them with the time you had them.", "LOG"))
        }

        // Weekly report, Sunday evening.
        for offset in 0...7 {
            let day = now.addingDays(offset)
            if Calendar.current.component(.weekday, from: day) == 1 {
                items.append((day.at(minutes: 19 * 60), "Your weekly report is ready",
                              "See how your sleep, stress and training moved this week, and your three goals for next week.", nil))
            }
        }

        // Gym rest timer.
        let rest = defaults.double(forKey: "restEnd")
        if rest > now.timeIntervalSince1970 {
            items.append((Date(timeIntervalSince1970: rest), "Rest over", "Time for your next set.", nil))
        }

        // Timed nap: one alert when the planned time is up.
        if let nap = store.activeNap, nap.plannedMin > 0 {
            items.append((nap.start.addingTimeInterval(Double(nap.plannedMin) * 60), "Nap time is up",
                          "Your \(nap.plannedMin)-minute nap is over. Open the app to end it.", nil))
        }

        if let z = snooze("waterSnooze") {
            items.removeAll { $0.3 == "WATER" && $0.0 < z }
        }

        center.removeAllPendingNotificationRequests()
        // iOS keeps at most 64 pending notifications; the soonest ones win.
        for item in items.filter({ $0.0 > now }).sorted(by: { $0.0 < $1.0 }).prefix(60) {
            let content = UNMutableNotificationContent()
            content.title = item.1
            content.body = item.2
            content.sound = .default
            if let category = item.3 { content.categoryIdentifier = category }
            let parts = Calendar.current.dateComponents([.year, .month, .day, .hour, .minute], from: item.0)
            let trigger = UNCalendarNotificationTrigger(dateMatching: parts, repeats: false)
            center.add(UNNotificationRequest(identifier: UUID().uuidString, content: content, trigger: trigger))
        }
    }

    // MARK: UNUserNotificationCenterDelegate

    func userNotificationCenter(_ center: UNUserNotificationCenter,
                                willPresent notification: UNNotification,
                                withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void) {
        completionHandler([.banner, .sound])
    }

    func userNotificationCenter(_ center: UNUserNotificationCenter,
                                didReceive response: UNNotificationResponse,
                                withCompletionHandler completionHandler: @escaping () -> Void) {
        let action = response.actionIdentifier
        DispatchQueue.main.async {
            let store = Store.shared
            let now = Date().timeIntervalSince1970
            switch action {
            case "W250":
                if store.settings.bottleMl > 0 { store.drinkBottle(fraction: 0.25) } else { store.addDrink(kind: .water, ml: 250) }
            case "W500":
                if store.settings.bottleMl > 0 { store.drinkBottle(fraction: 0.5) } else { store.addDrink(kind: .water, ml: 500) }
            case "WLATER":
                self.defaults.set(now + 45 * 60, forKey: "waterSnooze")
            case "TAKEN":
                store.markCreatineTaken()
            case "CLATER":
                self.defaults.set(now + 3600, forKey: "creatineSnooze")
            case "LLATER":
                self.defaults.set(now + 3600, forKey: "logSnooze")
            default: break
            }
            // Rebuild right away: iOS may suspend the app as soon as this handler
            // returns, so a delayed rebuild would leave the old schedule in place.
            self.rebuild()
            completionHandler()
        }
    }
}
