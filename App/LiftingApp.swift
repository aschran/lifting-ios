import SwiftUI

@main
struct LiftingApp: App {
    @Environment(\.scenePhase) private var scenePhase

    init() { AppHost.shared.open() }

    var body: some Scene {
        WindowGroup {
            Group {
                #if DEBUG
                if Demo.requested?.name == "popup" { PopUpGallery() } else { RootView() }
                #else
                RootView()
                #endif
            }
            .environment(AppHost.shared)
            .preferredColorScheme(.light)
            .onOpenURL { _ in AppHost.shared.showWorkout() }
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { AppHost.shared.becameActive() }
        }
    }
}
