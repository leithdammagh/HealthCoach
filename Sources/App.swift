import SwiftUI

@main
struct HealthCoachApp: App {
    @StateObject private var store = Store.shared
    @StateObject private var ble = BLEManager.shared
    @StateObject private var band = BandData.shared
    @Environment(\.scenePhase) private var scenePhase

    @AppStorage("onboarded") private var onboarded = false

    init() {
        Notifier.shared.setup()
        Background.register()
        // Also at launch, so a background relaunch by iOS (no screen shown) reconnects.
        BLEManager.shared.startIfPaired()
    }

    var body: some Scene {
        WindowGroup {
            TabView {
                TodayView().tabItem { Label("Today", systemImage: "house.fill") }
                NavigationStack { SleepDetailView() }.tabItem { Label("Sleep", systemImage: "moon.stars.fill") }
                NavigationStack { TrainingView() }.tabItem { Label("Training", systemImage: "figure.run") }
                NavigationStack { InsightsView() }.tabItem { Label("Coach", systemImage: "sparkles") }
                NavigationStack { LogView() }.tabItem { Label("Log", systemImage: "plus.circle.fill") }
            }
            .environmentObject(store)
            .environmentObject(ble)
            .environmentObject(band)
            .preferredColorScheme(.dark)
            .fullScreenCover(isPresented: Binding(get: { !onboarded }, set: { if !$0 { onboarded = true } })) {
                OnboardingView { onboarded = true }.environmentObject(store).preferredColorScheme(.dark)
            }
            .tint(Theme.accent)
            .onAppear {
                Notifier.shared.requestPermission()
                ble.startIfPaired()
            }
            .onChange(of: scenePhase) { _, phase in
                if phase == .active {
                    ble.autoConnect()
                    ble.syncIfStale()
                }
                if phase == .background { Background.schedule() }
            }
        }
    }
}

/// Shared card look.
struct Card<Content: View>: View {
    let title: String
    let symbol: String
    let content: Content

    init(title: String, symbol: String, @ViewBuilder content: () -> Content) {
        self.title = title
        self.symbol = symbol
        self.content = content()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Label(title, systemImage: symbol).font(.headline)
            content
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding()
        .panel()
    }
}

/// App-wide look: deep navy backdrop with softly outlined glass panels.
enum Theme {
    static let accent = Color(red: 0.0, green: 0.86, blue: 0.75)
    static let backdrop = LinearGradient(
        colors: [Color(red: 0.05, green: 0.08, blue: 0.16), Color(red: 0.02, green: 0.03, blue: 0.07)],
        startPoint: .top, endPoint: .bottom)
    static let ring = AngularGradient(
        colors: [Color(red: 0.0, green: 0.96, blue: 0.78), Color(red: 0.0, green: 0.67, blue: 1.0), Color(red: 0.59, green: 0.35, blue: 1.0), Color(red: 0.0, green: 0.96, blue: 0.78)],
        center: .center)
}

extension View {
    func panel(radius: CGFloat = 22) -> some View {
        self.background(Color.white.opacity(0.055), in: RoundedRectangle(cornerRadius: radius))
            .overlay(RoundedRectangle(cornerRadius: radius).stroke(Color.white.opacity(0.09), lineWidth: 1))
    }
}

struct EstimateBadge: View {
    var body: some View {
        Text("ESTIMATE")
            .font(.caption2.weight(.bold))
            .padding(.horizontal, 6).padding(.vertical, 2)
            .background(.orange.opacity(0.2), in: Capsule())
            .foregroundStyle(.orange)
    }
}
