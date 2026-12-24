import SwiftUI
import UIKit
import UserNotifications
import WorkoutCore

/// Four steps, each of which can be skipped.
struct FirstLaunch: View {
    @Environment(AppHost.self) private var host
    /// Remembered, because getting the key means leaving the app.
    @AppStorage("firstLaunchStep") private var step = 1
    @State private var healthAsked = false
    @State private var notifications = UNAuthorizationStatus.notDetermined

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 11) {
                header
                switch step {
                case 1: workouts
                case 2: permissions
                case 3: connect
                default: weights
                }
            }
            .page()
        }
        .id(step)
        .task {
            guard !host.isDemo else { return }
            healthAsked = host.health.wasAsked
            notifications = await host.notifier.status()
        }
    }

    private var header: some View {
        HStack {
            if step > 1 { TextLink("‹ Back") { step -= 1 } } else { Color.clear.frame(width: 60, height: 44) }
            Spacer()
            HStack(spacing: 6) {
                ForEach(1..<5) { index in
                    Capsule().fill(index == step ? Paint.blue : Color(hex: 0xb9bfca)).frame(width: index == step ? 22 : 8, height: 8)
                }
            }
            .accessibilityElement()
            .accessibilityLabel("Step \(step) of 4")
            Spacer()
            Color.clear.frame(width: 60, height: 44)
        }
    }

    private func title(_ text: String) -> some View { Text(text).size(23, .bold).accessibilityAddTraits(.isHeader) }

    @ViewBuilder private var workouts: some View {
        title("Your four workouts")
        Text("Done in order, on whatever days suit you.")
        ForEach(Letter.allCases, id: \.self) { letter in
            VStack(alignment: .leading, spacing: 4) {
                Text(letter.title).size(16, .bold)
                Text(exercises(letter)).size(15).second()
            }
            .padding(.horizontal, 13).padding(.vertical, 11)
            .frame(maxWidth: .infinity, alignment: .leading)
            .cardBack()
        }
        Pad.big("Set up") { step = 2 }
    }

    @ViewBuilder private var permissions: some View {
        title("Two permissions")
        // iOS doesn't tell the app whether reading was allowed, so this only says that it asked.
        permission("Apple Health", "Saves each workout and reads your heart rate. It stays in Apple Health.", done: healthAsked ? "Asked ✓" : nil) {
            Task { healthAsked = await host.health.ask() }
        }
        permission("Notifications", "Photo reminders, and “rest over” if your Watch isn't on.", done: notifications == .authorized ? "Done ✓" : nil) {
            if notifications == .denied, let settings = URL(string: UIApplication.openNotificationSettingsURLString) {
                // iOS only asks once.
                UIApplication.shared.open(settings)
                return
            }
            Task {
                _ = await host.notifier.ask()
                notifications = await host.notifier.status()
            }
        }
        VStack(alignment: .leading, spacing: 4) {
            Text("Your Watch").size(16, .bold)
            Text("Make sure this app is installed on it. It asks to read your heart rate the first time you start a workout.").second()
        }
        .padding(12).frame(maxWidth: .infinity, alignment: .leading).cardBack()
        Pad.big("Continue") { step = 3 }
        Text("You can skip these and allow them later.").second().frame(maxWidth: .infinity)
    }

    private func permission(_ title: String, _ detail: String, done: String?, ask: @escaping () -> Void) -> some View {
        HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 4) {
                Text(title).size(16, .bold)
                Text(detail).second()
            }
            Spacer(minLength: 0)
            if let done {
                Text(done).size(16, .bold).foregroundStyle(Paint.blue)
            } else {
                Button(action: ask) { Text("Allow").size(16, .semibold) }.buttonStyle(PadStyle(isWide: false))
            }
        }
        .padding(12)
        .cardBack()
    }

    @ViewBuilder private var connect: some View {
        if host.phone.hasKey {
            title("Connected ✓")
            Text("Workouts will be saved to your private log on GitHub.")
            if !host.phone.log.workouts.isEmpty { Text("\(count(host.phone.log.workouts.count, "past workout")) brought back.") }
            Pad.big("Continue") { step = 4 }
        } else {
            title("Connect your log")
            Text("Workouts are saved to your private GitHub repository, so Claude can read them.")
            if let problem = host.phone.memory.problem { ProblemBox(problem: problem, hasButton: false) }
            ConnectBox {}
            Pad("Not now") { step = 4 }
        }
    }

    @ViewBuilder private var weights: some View {
        let isLoaded = host.phone.memory.settingsLoaded
        let isMissing = host.phone.hasKey && !isLoaded && host.phone.memory.settingsProblem == nil
        title("Starting weights")
        if isMissing && host.phone.isUploading {
            Text("Loading your weights…")
        } else if isMissing {
            Text("Your weights didn't load. Check your internet, then try again.").foregroundStyle(Paint.warning)
            Pad("Try again") { Task { await host.phone.upload() } }
        } else {
            Text(isLoaded ? "Loaded from your private log. Tap any to change it."
                : "Add the ones you know. For the rest, the app helps you find a weight in the gym.")
        }
        if let mistake = host.phone.memory.settingsProblem, host.phone.hasKey { Text(mistake).foregroundStyle(Paint.warning) }
        WeightList(isFirstLaunch: true)
        Pad.big(isLoaded ? "Looks right" : "Done") { host.phone.finishSetUp() }.accessibilityIdentifier("finish-setup")
    }
}
