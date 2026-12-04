import SwiftUI

/// One concrete thing to do today, with the reason behind it.
struct CoachAction: Identifiable {
    let id: String
    let symbol: String
    let color: Color
    let title: String
    let why: String
    let priority: Int
}

/// Rule-based coach: turns today's numbers into a short, ordered to-do list.
/// It runs on the phone from your own data; it is not a language model.
struct Coach {
    var actions: [CoachAction] = []

    init(store: Store, band: BandData, now: Date = Date()) {
        let plan = Plan(store: store, band: band, now: now)
        let night = band.night(endingOn: now)
        var out: [CoachAction] = []

        // Sleep
        if let n = night {
            let a = SleepAnalysis(night: n, band: band, store: store, now: now)
            if n.asleepMinutes < 420 || a.debtMin > 180 {
                out.append(CoachAction(id: "bed", symbol: "bed.double.fill", color: .indigo,
                                       title: "Be in bed by \(a.bedtimeTonight.timeText)",
                                       why: "You slept \(hoursText(n.asleepMinutes)) and carry \(hoursText(a.debtMin)) of sleep debt this week. Tonight you need \(hoursText(a.needTonightMin)).",
                                       priority: 95))
            } else {
                out.append(CoachAction(id: "bed", symbol: "bed.double.fill", color: .indigo,
                                       title: "Keep your bedtime: \(a.bedtimeTonight.timeText)",
                                       why: "Last night was \(hoursText(n.asleepMinutes)). A steady bedtime is the strongest habit for deep sleep.",
                                       priority: 55))
            }
            if n.asleepMinutes > 0, n.minutes(stage: 3) * 100 / n.asleepMinutes < 13 {
                out.append(CoachAction(id: "deep", symbol: "moon.zzz.fill", color: .purple,
                                       title: "Protect deep sleep tonight",
                                       why: "Deep sleep was only \(n.minutes(stage: 3) * 100 / n.asleepMinutes)% last night. Finish eating and training 3 hours before bed and keep the room cool.",
                                       priority: 80))
            }
        }

        // Caffeine
        if let last = plan.lastCoffee, last > now {
            out.append(CoachAction(id: "coffee", symbol: "cup.and.saucer.fill", color: .brown,
                                   title: "Last coffee before \(last.timeText)",
                                   why: "Later than that and the estimate puts too much caffeine in your system at bedtime (\(plan.bedtime.timeText)).",
                                   priority: 60))
        } else if store.caffeineMg(on: now) > 0 {
            out.append(CoachAction(id: "coffee", symbol: "cup.and.saucer.fill", color: .brown,
                                   title: "No more caffeine today",
                                   why: plan.lastCoffeeNote, priority: 75))
        }

        // Water
        let left = store.goalMl(on: now) - store.hydrationMl(on: now)
        if left > 0 {
            let behind = store.paceTargetMl(at: now) - store.hydrationMl(on: now)
            out.append(CoachAction(id: "water", symbol: "drop.fill", color: .blue,
                                   title: "Drink \(left) ml more today",
                                   why: behind > 300 ? "You are about \(behind) ml behind an even pace. Start with a big glass now."
                                                     : "You are on pace. Keep following the reminders.",
                                   priority: behind > 300 ? 85 : 50))
        }

        // Creatine
        if store.settings.creatineReminder, !store.creatineTaken(on: now) {
            out.append(CoachAction(id: "creatine", symbol: "pills.fill", color: .mint,
                                   title: "Take your creatine (\(String(format: "%g", store.settings.creatineGrams)) g)",
                                   why: "It works by daily consistency. Your streak is \(store.creatineStreak) days.", priority: 65))
        }

        // Recovery and stress
        if let rhr = band.restingHR(on: now), let base = band.baseline(before: now, band.restingHR), Double(rhr) > base.value + 5 {
            out.append(CoachAction(id: "easy", symbol: "heart.fill", color: .red,
                                   title: "Take it easy today",
                                   why: "Resting heart rate is \(rhr) bpm against your usual \(Int(base.value)). That often means your body is still recovering.",
                                   priority: 90))
        }
        if let latest = band.stressSeries(on: now).last, latest.1 >= 60, now.timeIntervalSince(latest.0) < 3 * 3600 {
            out.append(CoachAction(id: "breathe", symbol: "wind", color: .teal,
                                   title: "5 minutes of slow breathing",
                                   why: "Your latest stress reading was \(latest.1). Breathe in for 4 seconds and out for 6.",
                                   priority: 88))
        }

        // Movement
        let steps = band.stepsTotal(on: now), goal = store.settings.stepGoal
        if band.hasData, steps < goal {
            out.append(CoachAction(id: "move", symbol: "figure.walk", color: .orange,
                                   title: "Walk \((goal - steps) / 110) minutes",
                                   why: "That closes the \(goal - steps) steps left to your goal, and daytime movement supports deep sleep.",
                                   priority: Calendar.current.component(.hour, from: now) >= 16 ? 70 : 45))
        }

        // Training today
        if let w = store.workouts(on: now).first(where: { !$0.done && $0.start > now }) {
            out.append(CoachAction(id: "session", symbol: w.sport.symbol, color: .green,
                                   title: "Prepare for \(w.sport.label.lowercased()) at \(w.start.timeText)",
                                   why: "Drink about 500 ml in the 2 hours before and have carbs an hour before. Tap Start in Training when you begin.",
                                   priority: 78))
        }

        // Check-in
        if store.checkIn(on: now).energy == 0 {
            out.append(CoachAction(id: "checkin", symbol: "face.smiling", color: .yellow,
                                   title: "Rate your energy and mood",
                                   why: "Two taps on Today. It is the only way the app can learn what affects how you feel.", priority: 40))
        }

        actions = out.sorted { $0.priority > $1.priority }
    }
}

struct Goal: Identifiable {
    let id = UUID()
    let symbol: String
    let title: String
    let target: String
    let basis: String
}

/// Personal goals set from your own first days of data. Empty until 3 days exist.
struct Goals {
    var daysCollected: Int
    var ready: Bool
    var items: [Goal] = []

    init(store: Store, band: BandData, now: Date = Date()) {
        daysCollected = band.baselineDays
        ready = daysCollected >= 3
        guard ready else { return }

        let nights = band.nights.suffix(7).filter { $0.inBedMinutes >= 180 }
        if !nights.isEmpty {
            let avg = nights.reduce(0) { $0 + $1.asleepMinutes } / nights.count
            let target = avg >= 465 ? 480 : min(480, avg + 30)
            items.append(Goal(symbol: "moon.stars.fill", title: "Sleep", target: "\(hoursText(target)) a night",
                              basis: "You average \(hoursText(avg)). The goal moves up 30 minutes at a time until it reaches 8 hours."))
            let deep = nights.reduce(0) { $0 + $1.minutes(stage: 3) } / nights.count
            items.append(Goal(symbol: "moon.zzz.fill", title: "Deep sleep", target: "\(hoursText(max(deep + 10, target * 15 / 100))) a night",
                              basis: "You average \(hoursText(deep)). The target is 15% of your sleep goal or 10 minutes above your average, whichever is higher."))
        }
        let stepDays = (1...7).map { band.stepsTotal(on: now.addingDays(-$0)) }.filter { $0 > 0 }
        if !stepDays.isEmpty {
            let avg = stepDays.reduce(0, +) / stepDays.count
            let target = min(12000, max(6000, (avg * 11 / 10 + 250) / 500 * 500))
            items.append(Goal(symbol: "figure.walk", title: "Steps", target: "\(target) a day",
                              basis: "You average \(avg). The goal is 10% above that, kept between 6,000 and 12,000."))
        }
        if let base = band.baseline(before: now, band.averageStress) {
            items.append(Goal(symbol: "leaf.fill", title: "Stress", target: "daily average under \(max(20, Int(base.value) - 5))",
                              basis: "Your average is \(Int(base.value)). The goal is 5 points lower."))
        }
        if let base = band.baseline(before: now, band.restingHR) {
            items.append(Goal(symbol: "heart.fill", title: "Resting heart rate", target: "at or under \(Int(base.value)) bpm",
                              basis: "Your average is \(Int(base.value)) bpm. It falls slowly with fitness and good sleep; the aim is to hold it or better."))
        }
        let plan = Plan(store: store, band: band, now: now)
        items.append(Goal(symbol: "drop.fill", title: "Water", target: "\(plan.waterMl) ml a day", basis: plan.waterNote + "."))
    }
}

/// Today's to-do list from the coach, with tick-off and a streak.
struct ActionsCard: View {
    @EnvironmentObject var store: Store
    @EnvironmentObject var band: BandData
    var limit = 3

    var body: some View {
        let all = Coach(store: store, band: band).actions
        let shown = Array(all.prefix(limit))
        let done = shown.filter { store.isDone($0.id) }.count
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text(limit <= 3 ? "Your 3 actions today" : "Everything your coach suggests").font(.headline)
                    Text(store.actionStreak > 0 ? "\(store.actionStreak)-day streak" : "Tick all three to start a streak")
                        .font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
                Text("\(done)/\(shown.count)").font(.system(.title3, design: .rounded).bold()).foregroundStyle(Theme.accent)
            }
            ForEach(shown) { action in
                let ticked = store.isDone(action.id)
                Button { store.toggleDone(action.id) } label: {
                    HStack(alignment: .top, spacing: 12) {
                        Image(systemName: action.symbol).font(.headline).foregroundStyle(action.color)
                            .frame(width: 40, height: 40).background(action.color.opacity(0.16), in: RoundedRectangle(cornerRadius: 12))
                        VStack(alignment: .leading, spacing: 3) {
                            Text(action.title).font(.subheadline.bold()).strikethrough(ticked)
                                .foregroundStyle(ticked ? Color.secondary : Color.primary)
                            Text(action.why).font(.caption).foregroundStyle(.secondary)
                                .multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true)
                        }
                        Spacer(minLength: 4)
                        Image(systemName: ticked ? "checkmark.circle.fill" : "circle").font(.title2)
                            .foregroundStyle(ticked ? Theme.accent : Color.secondary)
                    }
                    .padding(12)
                    .background(Color.white.opacity(ticked ? 0.03 : 0.06), in: RoundedRectangle(cornerRadius: 16))
                }
                .buttonStyle(.plain)
            }
            if shown.isEmpty { Text("Nothing needs your attention right now.").font(.subheadline).foregroundStyle(.secondary) }
        }
        .padding()
        .panel()
    }
}
