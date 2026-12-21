import Progression
import SwiftUI

struct ContentView: View {
    var body: some View {
        VStack(spacing: 8) {
            Text(Progression.appName)
                .font(.largeTitle.bold())
            Text("Version \(BuildInfo.version)")
            Text("Build \(BuildInfo.build)")
        }
    }
}
