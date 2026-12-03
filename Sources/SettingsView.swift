import SwiftUI

struct SettingsView: View {
    @EnvironmentObject var store: Store
    @Environment(\.dismiss) private var dismiss

    /// Bridges "minutes after midnight" settings to a time picker.
    private func time(_ keyPath: WritableKeyPath<AppSettings, Int>) -> Binding<Date> {
        Binding(
            get: { Date().at(minutes: store.settings[keyPath: keyPath]) },
            set: { newValue in
                let c = Calendar.current.dateComponents([.hour, .minute], from: newValue)
                store.settings[keyPath: keyPath] = (c.hour ?? 0) * 60 + (c.minute ?? 0)
            }
        )
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Stepper("Daily goal: \(store.settings.waterGoalMl) ml", value: $store.settings.waterGoalMl, in: 1000...6000, step: 100)
                    Toggle("Count other drinks toward goal", isOn: $store.settings.countOtherDrinks)
                    Toggle("Add 500 ml per training hour", isOn: $store.settings.addForTraining)
                    Toggle("Water reminders", isOn: $store.settings.waterReminders)
                    Stepper("Remind every \(store.settings.reminderIntervalMin) min", value: $store.settings.reminderIntervalMin, in: 30...240, step: 15)
                } header: { Text("Hydration") } footer: {
                    Text("Reminders restart from your last logged drink and stop once the goal is reached.")
                }

                Section {
                    DatePicker("Wake up", selection: time(\.wakeMin), displayedComponents: .hourAndMinute)
                    DatePicker("Bedtime", selection: time(\.bedMin), displayedComponents: .hourAndMinute)
                } header: { Text("Your day") } footer: {
                    Text("No water reminders are sent between bedtime and wake-up.")
                }

                Section {
                    Toggle("Caffeine cutoff reminder", isOn: $store.settings.caffeineReminders)
                    Stepper("Cutoff: \(store.settings.caffeineCutoffH) h before bed", value: $store.settings.caffeineCutoffH, in: 4...12)
                    Stepper("Daily limit: \(store.settings.caffeineDailyLimitMg) mg", value: $store.settings.caffeineDailyLimitMg, in: 100...800, step: 25)
                    Stepper("Half-life: \(String(format: "%g", store.settings.caffeineHalfLifeH)) h", value: $store.settings.caffeineHalfLifeH, in: 3...8, step: 0.5)
                } header: { Text("Caffeine") }

                Section {
                    Toggle("Daily creatine reminder", isOn: $store.settings.creatineReminder)
                    DatePicker("Time on rest days", selection: time(\.creatineMin), displayedComponents: .hourAndMinute)
                    Stepper("Dose: \(String(format: "%g", store.settings.creatineGrams)) g", value: $store.settings.creatineGrams, in: 1...10, step: 0.5)
                    Toggle("Pre-training carb reminders", isOn: $store.settings.carbReminders)
                } header: { Text("Creatine and fuelling") } footer: {
                    Text("On training days the creatine reminder moves to just after the session.")
                }

                Section {
                    ShareLink("Export all data (JSON)", item: store.fileURL)
                } header: { Text("Data") } footer: {
                    Text("Everything is stored on this iPhone only. This app gives general wellness guidance and is not medical advice.")
                }
            }
            .navigationTitle("Settings")
            .toolbar { Button("Done") { dismiss() } }
        }
    }
}
