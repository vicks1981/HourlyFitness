import SwiftUI
import SwiftData

@main
struct HourlyFitnessApp: App {
    private static var isRunningUnitTests: Bool {
        ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil
    }

    init() {
        guard !Self.isRunningUnitTests else { return }
        // Ensure UNUserNotificationCenter delegate is registered immediately on cold/background launches.
        _ = NotificationManager.shared
        _ = StoreManager.shared
    }

    var body: some Scene {
        WindowGroup {
            if Self.isRunningUnitTests {
                Color.clear
            } else {
                RootAppView()
                    .modelContainer(SharedDatabase.container)
            }
        }
    }
}

private struct RootAppView: View {
    @StateObject private var notifier = NotificationManager.shared
    @StateObject private var store = StoreManager.shared
    @StateObject private var healthKit = HealthKitService.shared

    var body: some View {
        Group {
            if notifier.hasCompletedOnboarding {
                DashboardView()
            } else {
                OnboardingView(notifier: notifier)
            }
        }
        .environmentObject(notifier)
        .environmentObject(store)
        .environmentObject(healthKit)
    }
}
