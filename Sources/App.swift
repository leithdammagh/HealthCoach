import SwiftUI

@main
struct HealthCoachApp: App {
    @StateObject private var store = Store.shared
    @StateObject private var ble = BLEManager()
    @StateObject private var band = BandData.shared
    @Environment(\.scenePhase) private var scenePhase

    init() { Notifier.shared.setup() }

    var body: some Scene {
        WindowGroup {
            TabView {
                TodayView().tabItem { Label("Today", systemImage: "heart.text.square.fill") }
                HydrationView().tabItem { Label("Hydration", systemImage: "drop.fill") }
                CaffeineView().tabItem { Label("Caffeine", systemImage: "cup.and.saucer.fill") }
                TrainingView().tabItem { Label("Training", systemImage: "figure.run") }
                BraceletView().tabItem { Label("Bracelet", systemImage: "dot.radiowaves.left.and.right") }
            }
            .environmentObject(store)
            .environmentObject(ble)
            .environmentObject(band)
            .preferredColorScheme(.dark)
            .tint(Color(red: 0.0, green: 0.86, blue: 0.75))
            .onAppear {
                Notifier.shared.requestPermission()
                ble.startIfPaired()
            }
            .onChange(of: scenePhase) { _, phase in
                if phase == .active {
                    ble.autoConnect()
                    ble.syncIfStale()
                }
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
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 20))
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
