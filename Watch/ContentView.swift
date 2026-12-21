import Progression
import SwiftUI

struct ContentView: View {
    var body: some View {
        VStack(spacing: 4) {
            Text(Progression.appName)
                .font(.title2.bold())
            Text("Version \(BuildInfo.version)")
            Text("Build \(BuildInfo.build)")
        }
    }
}
