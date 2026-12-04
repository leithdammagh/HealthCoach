import SwiftUI

struct WeekLine: Identifiable {
    let id = UUID()
    let name: String
    let value: String
    let change: String
    let better: Bool?
}

/// Last 7 days against the 7 before. All CALCULATED from stored data.
struct WeeklyReport {
    var lines: [WeekLine] = []
    var wins: [String] = []
    var watch: [String] = []

    private static func avg(_ xs: [Int]) -> Double? { xs.isEmpty ? nil : Double(xs.reduce(0, +)) / Double(xs.count) }

    init(store: Store, band: BandData, now: Date = Date()) {
        let this = (0..<7).map { now.addingDays(-$0) }
        let last = (7..<14).map { now.addingDays(-$0) }

        func add(_ name: String, _ unit: String, higherIsBetter: Bool, _ metric: (Date) -> Int?) {
            guard let a = Self.avg(this.compactMap(metric)) else { return }
            let b = Self.avg(last.compactMap(metric))
            var change = "first week"
            var better: Bool?
            if let b, b > 0 {
                let pct = Int(((a - b) / b * 100).rounded())
                change = pct == 0 ? "no change" : "\(pct > 0 ? "+" : "")\(pct)%"
                if abs(pct) >= 3 {
                    better = (pct > 0) == higherIsBetter
                    let text = "\(name) \(pct > 0 ? "up" : "down") \(abs(pct))% (now \(Int(a.rounded())) \(unit))"
                    if better == true { wins.append(text) } else { watch.append(text) }
                }
            }
            lines.append(WeekLine(name: name, value: "\(Int(a.rounded())) \(unit)", change: change, better: better))
        }

        add("Sleep", "min a night", higherIsBetter: true) { band.night(endingOn: $0)?.asleepMinutes }
        add("Deep sleep", "min a night", higherIsBetter: true) { band.night(endingOn: $0).map { $0.minutes(stage: 3) } }
        add("Resting heart rate", "bpm", higherIsBetter: false) { band.restingHR(on: $0) }
        add("HRV", "ms", higherIsBetter: true) { band.averageHRV(on: $0) }
        add("Stress", "average", higherIsBetter: false) { band.averageStress(on: $0) }
        add("Steps", "a day", higherIsBetter: true) { day in
            let s = band.stepsTotal(on: day)
            return s > 0 ? s : nil
        }
        add("Water", "ml a day", higherIsBetter: true) { day in
            let ml = store.hydrationMl(on: day)
            return ml > 0 ? ml : nil
        }
        add("Caffeine", "mg a day", higherIsBetter: false) { day in
            store.drinks(on: day).isEmpty ? nil : store.caffeineMg(on: day)
        }

        let sessions = this.reduce(0) { $0 + store.workouts(on: $1).filter { $0.done }.count }
        let minutes = this.reduce(0) { $0 + store.workouts(on: $1).filter { $0.done }.reduce(0) { $0 + $1.durationMin } }
        lines.append(WeekLine(name: "Training", value: "\(sessions) sessions, \(minutes) min", change: "", better: nil))
        let creatine = this.filter { store.creatineTaken(on: $0) }.count
        lines.append(WeekLine(name: "Creatine", value: "\(creatine) of 7 days", change: "", better: creatine >= 6 ? true : nil))
        let actions = this.reduce(0) { $0 + (store.actionsDone[dayKey($1)]?.count ?? 0) }
        lines.append(WeekLine(name: "Coach actions done", value: "\(actions)", change: "", better: nil))
    }
}

/// CALCULATED: how hard to train today, from readiness or, before it exists, last night's sleep.
struct StrainTarget {
    var title: String
    var detail: String
    var symbol: String
    var color: Color

    init(store: Store, band: BandData, now: Date = Date()) {
        var basis: Int?
        var source = ""
        if let r = band.readiness(on: now) { basis = r.score; source = "readiness \(r.score)%" }
        else if let n = band.night(endingOn: now) {
            let s = SleepAnalysis(night: n, band: band, store: store, now: now).score
            basis = s; source = "sleep score \(s)"
        }
        let past = store.workouts.filter { $0.done }.compactMap { SessionReport.load(for: $0, band: band, age: store.settings.age)?.load }
        let typical = past.count >= 3 ? past.reduce(0, +) / past.count : nil

        guard let score = basis else {
            title = "No target yet"
            detail = "A target appears after the first night of sleep data."
            symbol = "questionmark.circle"; color = .gray
            return
        }
        if score >= 67 {
            title = "Push"
            detail = "With \(source) you can train hard today" + (typical.map { ": aim for a load of \($0 * 11 / 10) to \($0 * 14 / 10), above your usual \($0)." } ?? ": 60 to 90 minutes with hard efforts.")
            symbol = "flame.fill"; color = .green
        } else if score >= 40 {
            title = "Maintain"
            detail = "With \(source), keep it moderate" + (typical.map { ": a load around \($0 * 7 / 10) to \($0)." } ?? ": 30 to 60 minutes at a steady effort.")
            symbol = "equal.circle.fill"; color = .yellow
        } else {
            title = "Recover"
            detail = "With \(source), favour rest or easy movement" + (typical.map { ": stay under a load of \($0 / 2)." } ?? ": a walk or under 30 minutes of light work.")
            symbol = "leaf.fill"; color = .orange
        }
    }
}

struct StrainCard: View {
    @EnvironmentObject var store: Store
    @EnvironmentObject var band: BandData
    var body: some View {
        let t = StrainTarget(store: store, band: band)
        HStack(alignment: .top, spacing: 14) {
            Image(systemName: t.symbol).font(.title2).foregroundStyle(t.color)
                .frame(width: 48, height: 48).background(t.color.opacity(0.16), in: RoundedRectangle(cornerRadius: 14))
            VStack(alignment: .leading, spacing: 4) {
                HStack { Text("Today's training: \(t.title)").font(.headline); CalculatedBadge() }
                Text(t.detail).font(.subheadline).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding()
        .panel()
    }
}

struct WeeklyView: View {
    @EnvironmentObject var store: Store
    @EnvironmentObject var band: BandData

    var body: some View {
        let report = WeeklyReport(store: store, band: band)
        let goals = Goals(store: store, band: band)
        Screen("Weekly report") {
            if !report.wins.isEmpty {
                Card(title: "Wins this week", symbol: "trophy.fill") {
                    ForEach(report.wins, id: \.self) { Label($0, systemImage: "arrow.up.right").font(.subheadline).foregroundStyle(.green) }
                }
            }
            if !report.watch.isEmpty {
                Card(title: "Keep an eye on", symbol: "eye.fill") {
                    ForEach(report.watch, id: \.self) { Label($0, systemImage: "exclamationmark.circle").font(.subheadline).foregroundStyle(.orange) }
                }
            }
            Card(title: "Last 7 days", symbol: "calendar") {
                if report.lines.isEmpty { Text("Not enough data yet.").foregroundStyle(.secondary) }
                ForEach(report.lines) { line in
                    HStack {
                        Text(line.name).font(.subheadline).foregroundStyle(.secondary)
                        Spacer()
                        Text(line.value).font(.subheadline.bold())
                        if !line.change.isEmpty {
                            Text(line.change).font(.caption.bold())
                                .foregroundStyle(line.better == true ? Color.green : line.better == false ? Color.orange : Color.secondary)
                                .frame(minWidth: 62, alignment: .trailing)
                        }
                    }
                }
                Footnote("Change compares with the 7 days before. Green means it moved in the healthier direction.")
            }
            Card(title: "Goals for next week", symbol: "target") {
                if goals.items.isEmpty { Text("Goals appear after 3 days of bracelet data.").font(.subheadline).foregroundStyle(.secondary) }
                ForEach(goals.items.prefix(3)) { g in
                    Label("\(g.title): \(g.target)", systemImage: g.symbol).font(.subheadline.bold())
                }
            }
        }
    }
}
