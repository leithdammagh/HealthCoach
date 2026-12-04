import SwiftUI
import Security

/// Stores the API key in the iPhone's Keychain, never in the app's files or backups.
enum Keychain {
    private static let account = "anthropic-api-key"

    static func set(_ value: String) {
        let base: [String: Any] = [kSecClass as String: kSecClassGenericPassword, kSecAttrAccount as String: account]
        SecItemDelete(base as CFDictionary)
        guard !value.isEmpty, let data = value.data(using: .utf8) else { return }
        var add = base
        add[kSecValueData as String] = data
        SecItemAdd(add as CFDictionary, nil)
    }

    static func get() -> String {
        let query: [String: Any] = [kSecClass as String: kSecClassGenericPassword, kSecAttrAccount as String: account,
                                    kSecReturnData as String: true, kSecMatchLimit as String: kSecMatchLimitOne]
        var out: AnyObject?
        guard SecItemCopyMatching(query as CFDictionary, &out) == errSecSuccess, let data = out as? Data else { return "" }
        return String(data: data, encoding: .utf8) ?? ""
    }
}

struct ChatMessage: Identifiable {
    let id = UUID()
    let fromUser: Bool
    let text: String
}

/// Optional AI coach. Nothing is sent anywhere unless you add your own API key
/// and send a message; each message carries a summary of your recent data.
final class AICoach: ObservableObject {
    @Published var messages: [ChatMessage] = []
    @Published var busy = false
    @Published var error = ""

    /// The last 14 days as compact text. This is exactly what leaves the phone.
    static func summary(store: Store, band: BandData, now: Date = Date()) -> String {
        let s = store.settings
        var lines: [String] = []
        lines.append("Profile: name \(s.name), age \(s.age == 0 ? "unknown" : String(s.age)), weight \(s.weightKg > 0 ? String(format: "%g kg", s.weightKg) : "unknown"), height \(s.heightCm > 0 ? String(format: "%g cm", s.heightCm) : "unknown").")
        lines.append("Sports: football, gym, padel (level \(String(format: "%g", s.padelLevel)), \(s.padelSide) side, working on \(s.padelFocus.joined(separator: ", "))), running, walking.")
        lines.append("Settings: usual wake \(store.wake(on: now).timeText), usual bedtime \(store.bedtime(on: now).timeText), water goal \(s.waterGoalMl) ml, step goal \(s.stepGoal), creatine \(String(format: "%g", s.creatineGrams)) g.")
        if let b = band.baseline(before: now, band.restingHR) { lines.append("Baseline resting HR \(Int(b.value)) bpm.") }
        if let b = band.baseline(before: now, band.averageHRV) { lines.append("Baseline HRV \(Int(b.value)) ms.") }
        if let b = band.baseline(before: now, band.averageStress) { lines.append("Baseline stress \(Int(b.value)) (0-100).") }
        lines.append("Daily data, newest first (blank = no data). Sleep is the night ending that morning:")
        for offset in 0..<14 {
            let day = now.addingDays(-offset)
            var parts: [String] = [dayKey(day)]
            if let n = band.night(endingOn: day) {
                parts.append("sleep \(n.asleepMinutes)min (\(n.start.timeText)-\(n.end.timeText)) deep \(n.minutes(stage: 3)) rem \(n.minutes(stage: 4)) awake \(n.minutes(stage: 5)) wakeups \(n.awakenings)")
            }
            if let v = band.restingHR(on: day) { parts.append("rhr \(v)") }
            if let v = band.averageHRV(on: day) { parts.append("hrv \(v)") }
            if let v = band.averageStress(on: day) { parts.append("stress \(v)") }
            let steps = band.stepsTotal(on: day)
            if steps > 0 { parts.append("steps \(steps)") }
            let drinks = store.drinks(on: day)
            if !drinks.isEmpty {
                parts.append("water \(store.hydrationMl(on: day))ml")
                let caf = drinks.filter { $0.caffeineMg > 0 }
                if !caf.isEmpty { parts.append("caffeine \(store.caffeineMg(on: day))mg at " + caf.map { $0.date.timeText }.joined(separator: "/")) }
            }
            if store.creatineTaken(on: day) { parts.append("creatine yes") }
            for w in store.workouts(on: day) where w.done {
                var t = "\(w.sport.rawValue) \(w.durationMin)min"
                if let k = w.kind { t += " \(k)" }
                if let f = w.focus, !f.isEmpty { t += " [\(f.joined(separator: "+"))]" }
                if let e = w.energy { t += " energy \(e)/5" }
                if let r = w.result, !r.isEmpty { t += " score \(r)" }
                if let won = w.won { t += won ? " won" : " lost" }
                if let l = SessionReport.load(for: w, band: band, age: s.age) { t += " avgHR \(l.avg) maxHR \(l.max) load \(l.load)" }
                parts.append(t)
            }
            let nap = store.napMinutes(on: day)
            if nap > 0 { parts.append("nap \(nap)min") }
            let c = store.checkIn(on: day)
            if c.energy > 0 { parts.append("energy \(c.energy)/5") }
            if c.mood > 0 { parts.append("mood \(c.mood)/5") }
            if let h = store.habits[dayKey(day)], !h.isEmpty { parts.append("habits: " + h.joined(separator: ", ")) }
            if parts.count > 1 { lines.append(parts.joined(separator: "; ")) }
        }
        return lines.joined(separator: "\n")
    }

    func send(_ text: String, store: Store, band: BandData, model: String) {
        let key = Keychain.get()
        guard !key.isEmpty, !busy else { return }
        messages.append(ChatMessage(fromUser: true, text: text))
        busy = true
        error = ""

        let system = """
        You are the personal health and performance coach inside the user's own app. Their data comes from a budget wrist bracelet (heart rate every 5 minutes, stress and HRV every 30, estimated sleep stages) plus what they log by hand. Base every answer on the data below and cite the specific days and numbers you used. When the data is too thin to support a conclusion, say so plainly instead of guessing. Distinguish associations from causes. Give concrete, prioritised actions. Keep answers short and easy to read on a phone: plain sentences and short lists, no tables. You give general wellness guidance, not medical advice; suggest seeing a doctor for anything that could be a medical problem. Current time: \(Date().formatted(date: .complete, time: .shortened)).

        DATA
        \(Self.summary(store: store, band: band))
        """
        let history = messages.suffix(12).map { ["role": $0.fromUser ? "user" : "assistant", "content": $0.text] }
        let body: [String: Any] = ["model": model, "max_tokens": 1024, "system": system, "messages": history]

        var request = URLRequest(url: URL(string: "https://api.anthropic.com/v1/messages")!)
        request.httpMethod = "POST"
        request.timeoutInterval = 90
        request.setValue(key, forHTTPHeaderField: "x-api-key")
        request.setValue("2023-06-01", forHTTPHeaderField: "anthropic-version")
        request.setValue("application/json", forHTTPHeaderField: "content-type")
        request.httpBody = try? JSONSerialization.data(withJSONObject: body)

        URLSession.shared.dataTask(with: request) { data, _, err in
            var reply: String?
            var problem = err?.localizedDescription ?? ""
            if let data, let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
                if let content = json["content"] as? [[String: Any]] {
                    reply = content.compactMap { $0["text"] as? String }.joined(separator: "\n")
                } else if let e = json["error"] as? [String: Any], let m = e["message"] as? String {
                    problem = m
                }
            }
            DispatchQueue.main.async {
                self.busy = false
                if let reply, !reply.isEmpty {
                    self.messages.append(ChatMessage(fromUser: false, text: reply))
                } else {
                    self.error = problem.isEmpty ? "No answer came back." : problem
                }
            }
        }.resume()
    }
}

struct AICoachView: View {
    @EnvironmentObject var store: Store
    @EnvironmentObject var band: BandData
    @StateObject private var coach = AICoach()
    @AppStorage("aiModel") private var model = "claude-sonnet-5-5"
    @State private var key = ""
    @State private var hasKey = false
    @State private var draft = ""
    @State private var showData = false

    private let starters = ["Why was my sleep like that last night?", "What should I focus on today?", "How does padel or football affect my recovery?", "What is my best time for coffee?", "Am I improving?"]

    private var setup: some View {
        Card(title: "Turn on the AI coach", symbol: "key.fill") {
            Text("The AI coach answers questions about your own data. It needs your personal Anthropic API key, from console.anthropic.com. Each question is charged to that key, usually a fraction of a cent.")
                .font(.subheadline).fixedSize(horizontal: false, vertical: true)
            Text("When you send a question, a text summary of your last 14 days (sleep, heart rate, stress, steps, logs, training, profile) is sent to Anthropic to produce the answer. Nothing is sent before that, and you can read the exact text first.")
                .font(.subheadline).foregroundStyle(.orange).fixedSize(horizontal: false, vertical: true)
            SecureField("Paste your API key", text: $key).textFieldStyle(.roundedBorder)
                .textInputAutocapitalization(.never).autocorrectionDisabled()
            BigButton(title: "Save key and turn on", symbol: "checkmark", disabled: key.trimmingCharacters(in: .whitespaces).count < 20) {
                Keychain.set(key.trimmingCharacters(in: .whitespacesAndNewlines))
                key = ""
                hasKey = true
            }
            Button("See exactly what would be sent") { showData = true }.font(.subheadline.bold())
        }
    }

    private var chat: some View {
        VStack(spacing: 12) {
            if coach.messages.isEmpty {
                Card(title: "Ask your coach", symbol: "sparkles") {
                    ForEach(starters, id: \.self) { q in
                        Button { coach.send(q, store: store, band: band, model: model) } label: {
                            Text(q).font(.subheadline.bold()).multilineTextAlignment(.leading)
                                .frame(maxWidth: .infinity, alignment: .leading).padding(12).panel(radius: 12)
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
            ForEach(coach.messages) { m in
                Text(m.text).font(.subheadline).textSelection(.enabled)
                    .padding(12)
                    .foregroundStyle(m.fromUser ? Color.black : Color.primary)
                    .background(m.fromUser ? Theme.accent : Color.white.opacity(0.07), in: RoundedRectangle(cornerRadius: 16))
                    .frame(maxWidth: .infinity, alignment: m.fromUser ? .trailing : .leading)
            }
            if coach.busy { HStack { ProgressView(); Text("Thinking…").font(.subheadline).foregroundStyle(.secondary); Spacer() } }
            if !coach.error.isEmpty { Text(coach.error).font(.caption).foregroundStyle(.orange).frame(maxWidth: .infinity, alignment: .leading) }
            HStack {
                TextField("Ask about your health…", text: $draft, axis: .vertical).textFieldStyle(.roundedBorder).lineLimit(1...4)
                Button {
                    let q = draft.trimmingCharacters(in: .whitespacesAndNewlines)
                    draft = ""
                    if !q.isEmpty { coach.send(q, store: store, band: band, model: model) }
                } label: { Image(systemName: "arrow.up.circle.fill").font(.system(size: 34)) }
                .disabled(coach.busy)
            }
            Card(title: "Settings", symbol: "gearshape.fill") {
                Picker("Model", selection: $model) {
                    Text("Haiku (fastest, cheapest)").tag("claude-haiku-5-5")
                    Text("Sonnet (balanced)").tag("claude-sonnet-5-5")
                    Text("Opus (most thorough)").tag("claude-opus-5-5")
                }
                Button("See exactly what is sent") { showData = true }
                Button("Remove my API key", role: .destructive) { Keychain.set(""); hasKey = false; coach.messages = [] }
                Footnote("Answers are generated by an AI model from your data summary. They can be wrong; treat them as suggestions, not medical advice.")
            }
        }
    }

    var body: some View {
        Screen("AI coach") {
            if hasKey { chat } else { setup }
        }
        .onAppear { hasKey = !Keychain.get().isEmpty }
        .sheet(isPresented: $showData) {
            NavigationStack {
                ScrollView { Text(AICoach.summary(store: store, band: band)).font(.caption.monospaced()).padding().textSelection(.enabled) }
                    .navigationTitle("Data summary").navigationBarTitleDisplayMode(.inline)
                    .toolbar { Button("Done") { showData = false } }
            }
        }
    }
}
