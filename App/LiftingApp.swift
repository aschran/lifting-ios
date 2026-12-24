import SwiftUI

@main
struct LiftingApp: App {
    @Environment(\.scenePhase) private var scenePhase

    init() { AppHost.shared.open() }

    var body: some Scene {
        WindowGroup {
            Group {
                #if DEBUG
                if let name = Demo.requested?.name, name.hasPrefix("popup") {
                    PopUpGallery(isSecond: name == "popup-more")
                } else {
                    RootView()
                }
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
