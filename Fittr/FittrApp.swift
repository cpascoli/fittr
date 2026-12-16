import SwiftData
import SwiftUI

/// Which way up the app may be. The project allows landscape so that one
/// screen can use it; this holds every other screen to portrait.
@MainActor
enum InterfaceOrientation {
    private(set) static var landscapeAllowed = false

    static func allowLandscape(_ allowed: Bool) {
        guard allowed != landscapeAllowed else { return }
        landscapeAllowed = allowed
        // Ask UIKit to look again; turning it off also rotates the screen back.
        for case let scene as UIWindowScene in UIApplication.shared.connectedScenes {
            for window in scene.windows {
                window.rootViewController?.setNeedsUpdateOfSupportedInterfaceOrientations()
            }
        }
    }
}

final class FittrAppDelegate: NSObject, UIApplicationDelegate {
    func application(
        _ application: UIApplication,
        supportedInterfaceOrientationsFor window: UIWindow?
    ) -> UIInterfaceOrientationMask {
        InterfaceOrientation.landscapeAllowed ? .allButUpsideDown : .portrait
    }
}

@main
struct FittrApp: App {
    @UIApplicationDelegateAdaptor(FittrAppDelegate.self) private var appDelegate
    @State private var presentedSession: WorkoutSession?
    @State private var storeState: StoreState

    init() {
        if LaunchArguments.isUITesting {
            FittrDependencies.shared.configureForUITesting()
        }
        // A store that will not open is a state to render, not a reason to trap:
        // this device holds the only copy of the training history.
        _storeState = State(initialValue: FittrSchema.openStore(inMemory: LaunchArguments.isUITesting))
    }

    var body: some Scene {
        WindowGroup {
            Group {
                switch storeState {
                case .ready(let container):
                    ContentView(presentedSession: $presentedSession)
                        .modelContainer(container)
                case .failed(let failure):
                    StoreRecoveryView(failure: failure) {
                        storeState = FittrSchema.openStore(inMemory: LaunchArguments.isUITesting)
                    }
                }
            }
            .preferredColorScheme(.dark)
        }
    }
}

struct ContentView: View {
    @Environment(\.modelContext) private var modelContext
    @Query private var settings: [AppSettings]
    @Query private var profiles: [UserProfile]
    @Binding var presentedSession: WorkoutSession?
    @State private var didSeed = false

    var body: some View {
        Group {
            if let settings = settings.first, let profile = profiles.first, !settings.hasCompletedOnboarding, !LaunchArguments.isUITesting {
                OnboardingView(profile: profile, settings: settings)
            } else {
                RootTabView(presentedSession: $presentedSession)
            }
        }
        .task {
            guard !didSeed else { return }
            didSeed = true
            FittrDependencies.shared.attach(context: modelContext)
            try? SeedService.seedIfNeeded(in: modelContext)
            if LaunchArguments.demoData {
                try? DemoData.load(in: modelContext)
            }
            try? MusicAssignmentRepair.detachExerciseTracksFromTemplates(in: modelContext)
            if LaunchArguments.isUITesting, let settings = try? modelContext.fetch(FetchDescriptor<AppSettings>()).first {
                settings.hasCompletedOnboarding = true
                try? modelContext.save()
            }
            await CalendarSyncService.reconcile(in: modelContext)
            await WorkoutReminderService.reconcile(in: modelContext)
            await HealthActivitySyncService.sync(in: modelContext)
        }
    }
}
