import Foundation
import UserNotifications

/// Schedules local notifications from logged data. iOS runs these even when the
/// app is closed, but their text is fixed at scheduling time, so everything is
/// rebuilt after each log entry or settings change.
final class Notifier: NSObject, UNUserNotificationCenterDelegate {
    static let shared = Notifier()
    private let center = UNUserNotificationCenter.current()
    private var pending = false

    func setup() {
        center.delegate = self
        let bottle = Store.shared.settings.bottleMl > 0
        let w250 = UNNotificationAction(identifier: "W250", title: bottle ? "Drank a quarter bottle" : "Log 250 ml", options: [])
        let w500 = UNNotificationAction(identifier: "W500", title: bottle ? "Drank half a bottle" : "Log 500 ml", options: [])
        let taken = UNNotificationAction(identifier: "TAKEN", title: "Taken", options: [])
        center.setNotificationCategories([
            UNNotificationCategory(identifier: "WATER", actions: [w250, w500], intentIdentifiers: [], options: []),
            UNNotificationCategory(identifier: "CREATINE", actions: [taken], intentIdentifiers: [], options: []),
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

    private func rebuild() {
        let store = Store.shared
        let s = store.settings
        let now = Date()
        var items: [(Date, String, String, String?)] = []  // fire date, title, body, category

        // Water: evenly spaced through the waking day, restarting from the last drink.
        if s.waterReminders {
            let step = Double(max(30, s.reminderIntervalMin)) * 60
            for offset in 0...1 {
                let day = now.addingDays(offset)
                let wake = store.wake(on: day), bed = store.bedtime(on: day)
                let goal = store.goalMl(on: day)
                var t: Date
                if offset == 0 {
                    if store.hydrationMl(on: day) >= goal { continue }
                    let last = store.drinks(on: day).last?.date ?? wake
                    t = max(last.addingTimeInterval(step), now.addingTimeInterval(60), wake)
                } else {
                    t = wake.addingTimeInterval(30 * 60)
                }
                var count = 0
                while t < bed.addingTimeInterval(-30 * 60), count < 10 {
                    let target = store.paceTargetMl(at: t)
                    let body = offset == 0
                        ? "Logged so far: \(store.hydrationMl(on: day)) ml of \(goal) ml. On an even pace you would be near \(target) ml by now (estimate)."
                        : "Goal today: \(goal) ml. Around \(target) ml by now keeps you on pace (estimate)."
                    items.append((t, "Time for water", body, "WATER"))
                    t = t.addingTimeInterval(step)
                    count += 1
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
            items.append((w.start.addingTimeInterval(-10 * 60), "Weigh in before you start",
                          "Log your pre-workout weight to estimate fluid loss afterwards.", nil))
            items.append((w.end.addingTimeInterval(5 * 60), "\(w.sport.label) done",
                          "Log your post-workout weight and start rehydrating. Carbs plus protein within the hour support recovery.", "WATER"))
        }

        // Creatine: daily, moved to after training on workout days.
        if s.creatineReminder {
            for offset in 0...6 {
                let day = now.addingDays(offset)
                if store.creatineTaken(on: day) { continue }
                var t = day.at(minutes: s.creatineMin)
                if let w = store.workouts(on: day).max(by: { $0.end < $1.end }) {
                    t = w.end.addingTimeInterval(10 * 60)
                }
                items.append((t, "Creatine", "Take your \(String(format: "%g", s.creatineGrams)) g with a glass of water.", "CREATINE"))
            }
        }

        // Caffeine cutoff.
        if s.caffeineReminders {
            for offset in 0...2 {
                let day = now.addingDays(offset)
                let body = offset == 0
                    ? "About \(Int(store.caffeineActive(at: store.caffeineCutoff(on: day)))) mg estimated still active. Bedtime is in \(s.caffeineCutoffH) hours, so switch to water or decaf."
                    : "Bedtime is in \(s.caffeineCutoffH) hours. Switch to water or decaf."
                items.append((store.caffeineCutoff(on: day), "Caffeine cutoff", body, nil))
            }
        }

        // Timed nap: one alert when the planned time is up.
        if let nap = store.activeNap, nap.plannedMin > 0 {
            items.append((nap.start.addingTimeInterval(Double(nap.plannedMin) * 60), "Nap time is up",
                          "Your \(nap.plannedMin)-minute nap is over. Open the app to end it.", nil))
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
            switch action {
            case "W250":
                if Store.shared.settings.bottleMl > 0 { Store.shared.drinkBottle(fraction: 0.25) }
                else { Store.shared.addDrink(kind: .water, ml: 250) }
            case "W500":
                if Store.shared.settings.bottleMl > 0 { Store.shared.drinkBottle(fraction: 0.5) }
                else { Store.shared.addDrink(kind: .water, ml: 500) }
            case "TAKEN": Store.shared.markCreatineTaken()
            default: break
            }
            completionHandler()
        }
    }
}
