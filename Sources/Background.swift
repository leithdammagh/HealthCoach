import Foundation
import BackgroundTasks
import UserNotifications

/// Background refresh: iOS decides when to run it (typically a few times a day,
/// more often for apps you open regularly). Each run reconnects and syncs.
enum Background {
    static let id = "com.leith.healthcoach.refresh"

    static func register() {
        BGTaskScheduler.shared.register(forTaskWithIdentifier: id, using: nil) { task in
            handle(task)
        }
    }

    static func schedule() {
        let request = BGAppRefreshTaskRequest(identifier: id)
        request.earliestBeginDate = Date(timeIntervalSinceNow: 30 * 60)
        try? BGTaskScheduler.shared.submit(request)
    }

    private static func handle(_ task: BGTask) {
        schedule()
        var finished = false
        let finish: (Bool) -> Void = { ok in
            if !finished { finished = true; task.setTaskCompleted(success: ok) }
        }
        task.expirationHandler = { DispatchQueue.main.async { finish(false) } }
        DispatchQueue.main.async {
            let ble = BLEManager.shared
            ble.startIfPaired()
            ble.sync(days: 1)
            DispatchQueue.main.asyncAfter(deadline: .now() + 24) { finish(true) }
        }
    }
}

/// Notifications raised right after a sync, from the fresh bracelet data.
enum Alerts {
    private static func post(_ title: String, _ body: String) {
        let content = UNMutableNotificationContent()
        content.title = title
        content.body = body
        content.sound = .default
        UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: UUID().uuidString, content: content, trigger: nil))
    }

    static func evaluate(now: Date = Date()) {
        let band = BandData.shared, store = Store.shared, d = UserDefaults.standard

        // Morning sleep report: once per night, when the night has clearly ended.
        if let n = band.night(endingOn: now), d.string(forKey: "sleepReported") != dayKey(now) {
            let hour = Calendar.current.component(.hour, from: now)
            let endKey = Int(n.end.timeIntervalSince1970)
            let movedSince = band.steps.filter { $0.key >= endKey - 900 }.reduce(0) { $0 + $1.value.steps } > 20
            let settled = now.timeIntervalSince(n.end) > 45 * 60
            if hour >= 5, now.timeIntervalSince(n.end) < 8 * 3600, movedSince || settled {
                d.set(dayKey(now), forKey: "sleepReported")
                let a = SleepAnalysis(night: n, band: band, store: store, now: now)
                let lo = Int(n.start.timeIntervalSince1970)
                let lowest = band.hr.filter { $0.key >= lo && $0.key <= endKey }.map { $0.value }.min()
                var lines = [
                    "Asleep \(hoursText(n.asleepMinutes)) (\(n.start.timeText) to \(n.end.timeText)), sleep score \(a.score).",
                    "Deep \(hoursText(n.minutes(stage: 3))), light \(hoursText(n.minutes(stage: 2))), REM \(hoursText(n.minutes(stage: 4))), woke \(n.awakenings) times.",
                ]
                if let lowest { lines.append("Lowest heart rate \(lowest) bpm.") }
                if let r = band.readiness(on: now) { lines.append("Readiness \(r.score)%.") }
                lines.append(n.asleepMinutes < 390 ? "Short night: keep today light and be in bed by \(a.bedtimeTonight.timeText)."
                             : a.score >= 75 ? "Solid night. A normal training day is reasonable."
                             : "Average night. Protect tonight: bed by \(a.bedtimeTonight.timeText).")
                post("Good morning! Your sleep recap", lines.joined(separator: " "))
            }
        }

        // Stress: two elevated readings in a row, at most one alert every 2 hours, never at night.
        let readings = band.stressSeries(on: now)
        if readings.count >= 2, now > store.wake(on: now), now < store.bedtime(on: now) {
            let lastTwo = readings.suffix(2).map { $0.1 }
            let base = band.baseline(before: now, band.averageStress)?.value
            let threshold = max(60, Int((base ?? 45) + 15))
            let fresh = now.timeIntervalSince(readings[readings.count - 1].0) < 75 * 60
            let cooled = now.timeIntervalSince1970 - d.double(forKey: "stressAlertAt") > 2 * 3600
            if fresh, cooled, lastTwo.allSatisfy({ $0 >= threshold }) {
                d.set(now.timeIntervalSince1970, forKey: "stressAlertAt")
                let recent = Int(now.timeIntervalSince1970) - 1800
                let still = band.steps.filter { $0.key >= recent - 900 }.reduce(0) { $0 + $1.value.steps } < 100
                let usual = base.map { " against your usual \(Int($0))" } ?? ""
                post("Your stress is elevated",
                     "Last two readings: \(lastTwo[0]) and \(lastTwo[1])\(usual)\(still ? ", while you were not moving" : ""). Take 5 minutes of slow breathing; open the app for a guided one. This is a wearable estimate, not a diagnosis.")
            }
        }
    }
}
