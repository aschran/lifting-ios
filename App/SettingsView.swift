import SwiftUI
import UIKit
import WorkoutCore

struct SettingsView: View {
    @Environment(AppHost.self) private var host

    var body: some View {
        let phone = host.phone
        ScrollView {
            VStack(alignment: .leading, spacing: 11) {
                Text("Settings").size(23, .bold).accessibilityAddTraits(.isHeader)
                ListLine("My weights") { host.sheet = .myWeights }
                Toggle(isOn: Binding(get: { phone.memory.photoReminder }, set: { phone.setPhotoReminder($0) })) {
                    Text("Photo reminder").size(16, .bold)
                }
                .tint(Paint.blue)
                .padding(12).cardBack()
                ListLine("Workout log", detail: !phone.hasKey ? "Not connected" : phone.waiting > 0 ? "\(phone.waiting) waiting" : "All saved ✓") {
                    host.sheet = .log
                }
                Text("Lifting \(BuildInfo.label), program \(Program.version)").size(14).second()
            }
            .page()
        }
    }
}

/// Every exercise's weight. Replacements have their own, listed below.
struct WeightList: View {
    @Environment(AppHost.self) private var host
    /// During first launch, exercises nobody has a weight for yet say so.
    var isFirstLaunch = false

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            ForEach(Program.slots, id: \.slot) { rules in row(rules.slot, rules.exercise, letter: rules.letter) }
            if !isFirstLaunch {
                Text("Replacements").size(16, .bold).padding(.top, 8)
                ForEach(Program.slots.filter { $0.replacement != nil }, id: \.slot) { rules in
                    row(rules.slot, rules.replacement!, letter: rules.letter)
                }
            }
        }
    }

    private func row(_ slot: Slot, _ exercise: Exercise, letter: Letter) -> some View {
        let isTwice = Program.slots.count { $0.exercise == exercise || $0.replacement == exercise } > 1
        let weight = host.phone.savedWeight(slot, exercise)
        return Button { host.sheet = .baseWeight(slot, exercise) } label: {
            HStack {
                Text(exercise.title + (isTwice ? " (\(letter.rawValue))" : ""))
                Spacer()
                Text(weight.map(exercise.label) ?? (isFirstLaunch && !host.phone.memory.settingsLoaded ? "Add" : "Find it in the gym")).second()
                Text("✎").second()
            }
            .padding(.horizontal, 12).frame(minHeight: 46).cardBack().contentShape(.rect)
        }
        .buttonStyle(.plain)
    }
}

struct MyWeightsSheet: View {
    var body: some View {
        SheetTitle("My weights")
        WeightList()
    }
}

struct BaseWeightSheet: View {
    @Environment(AppHost.self) private var host
    let slot: Slot
    let exercise: Exercise
    @State private var weight: Double?

    var body: some View {
        let saved = host.phone.savedWeight(slot, exercise)
        let new = weight ?? saved ?? Finding.lightest(exercise), isTooHard = host.phone.isTooHard(slot, exercise)
        SheetTitle(exercise.title)
        WeightPicker(exercise: exercise, weight: Binding(get: { new }, set: { weight = $0 }))
        Text("A new weight restarts the count toward an increase.").second().multilineTextAlignment(.center).frame(maxWidth: .infinity)
        if isTooHard { Text("Bodyweight was too hard, so you're doing its replacement. Save to try \(exercise.inSentence) again.") }
        Pad("Save", look: .go) {
            if new != saved || isTooHard {
                let countsToday = host.phone.setWeight(new, slot, exercise)
                if !countsToday, let line = host.phone.session?.state[slot], line.exercise == exercise {
                    host.say("Saved for next time. Today stays at \(exercise.label(line.weight)).")
                }
            }
            host.sheet = host.phone.memory.isSetUp ? .myWeights : nil
        }
    }
}

// MARK: - The private log

struct LogSheet: View {
    @Environment(AppHost.self) private var host

    var body: some View {
        let phone = host.phone
        SheetTitle("Workout log")
        if let problem = phone.memory.problem { ProblemBox(problem: problem) }
        if let mistake = phone.memory.settingsProblem, phone.hasKey {
            VStack(alignment: .leading, spacing: 8) {
                Text("Starting weights not found").size(16, .bold)
                Text("You're connected. \(mistake) Add your weights by hand for now.").size(15).second()
                Pad("Add weights") { host.sheet = .myWeights }
            }
            .panel(Paint.card)
        }
        if phone.hasKey, let connection = phone.memory.connection {
            fact("Status", phone.waiting > 0 ? "\(phone.waiting) waiting" : "All saved ✓")
            fact("Saved to", "\(GitHubLog.repository), private")
            fact("Access key", connection.ends.map { "Ends \($0.formatted(.dateTime.month(.abbreviated).day().year()))" } ?? "No end date")
            Pad(phone.isUploading ? "Uploading…" : "Upload now") { Task { await phone.upload() } }.disabled(phone.isUploading)
            Pad("Replace the key") { host.sheet = .replaceKey }
            Pad("Disconnect") { host.sheet = .disconnect }
            Text("With no internet, workouts wait here and upload later. The app reminds you two weeks before the key ends.").second()
        } else {
            Text("Not connected. Workouts stay on this phone until you connect."
                + (phone.waiting > 0 ? " \(phone.waiting) waiting." : ""))
            ConnectBox { host.sheet = .log }
        }
    }

    private func fact(_ name: String, _ value: String) -> some View {
        HStack {
            Text(name)
            Spacer()
            Text(value).size(16, .bold)
        }
        .padding(12).cardBack()
    }
}

struct ReplaceKeySheet: View {
    @Environment(AppHost.self) private var host

    var body: some View {
        SheetTitle("Replace the key")
        TextLink("‹ Workout log") { host.sheet = .log }
        if let problem = host.phone.memory.problem { ProblemBox(problem: problem, hasButton: false) }
        ConnectBox { host.sheet = .log }
    }
}

struct DisconnectSheet: View {
    @Environment(AppHost.self) private var host

    var body: some View {
        SheetTitle("Disconnect your log?")
        Text("Workouts will stay on this phone. Nothing already saved to GitHub is deleted. You can connect again later, and waiting workouts will upload then.")
        Pad("Disconnect", look: .go) {
            host.phone.disconnect()
            host.sheet = .log
        }
        Pad("Keep connected") { host.sheet = .log }
    }
}

/// One message and at most one thing to do for each failure.
struct ProblemBox: View {
    @Environment(AppHost.self) private var host
    let problem: LogProblem
    var hasButton = true

    var body: some View {
        let (title, detail, button) = text
        VStack(alignment: .leading, spacing: 8) {
            Text(title).size(16, .bold)
            Text(detail).size(15).second()
            if hasButton, let button {
                Pad(button) {
                    if problem == .cannotWrite {
                        UIApplication.shared.open(URL(string: "https://github.com/settings/personal-access-tokens")!)
                    } else {
                        host.sheet = .replaceKey
                    }
                }
            }
        }
        .panel(Paint.card)
    }

    private var text: (String, String, String?) {
        switch problem {
        case .keyEnded:
            ("Your access key has ended", "Your workouts are safe on this phone. Make a new key to upload them.", "Replace the key")
        case .keyRejected: ("That key didn't work", "Copy the whole key from GitHub and paste it again.", "Try again")
        case .cannotWrite:
            ("The app can't save to your log", "The key can read it but not write. Set Contents to “Read and write”.", "Fix it on GitHub")
        case .noInternet: ("No internet", "Nothing to do. Your workouts will upload when you're back online.", nil)
        case .noRepository:
            ("The key doesn't open your log", "Make a key that includes \(GitHubLog.repository).", "Replace the key")
        case .other(let detail): ("Something went wrong", detail + " Your workouts are safe on this phone.", nil)
        }
    }
}

struct ConnectBox: View {
    @Environment(AppHost.self) private var host
    let done: () -> Void
    @State private var key = ""
    @State private var isConnecting = false

    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            Text("1. Create an access key on GitHub").size(16, .bold)
            Text("The app opens GitHub with as much filled in as it can. Check these:")
            fact("Repository access", "Only \(GitHubLog.repository)")
            fact("Contents", "Read and write")
            fact("Expires", "1 year")
            Pad("Open GitHub", look: .inPanel) { UIApplication.shared.open(GitHubLog.newKeyPage) }
            Text("2. Copy the key, then come back").size(16, .bold)
            Pad(key.isEmpty ? "Paste key" : "✓ Key pasted: ••••••••", look: .inPanel) {
                key = UIPasteboard.general.string?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
                if key.isEmpty { host.say("There's nothing to paste yet") }
            }
        }
        .panel()
        Pad(isConnecting ? "Connecting…" : "Connect", look: .go) {
            isConnecting = true
            Task {
                let worked = await host.phone.connect(key)
                isConnecting = false
                key = ""
                if worked {
                    host.say("Connected")
                    done()
                }
            }
        }
        .disabled(key.isEmpty || isConnecting)
    }

    private func fact(_ name: String, _ value: String) -> some View {
        HStack {
            Text(name)
            Spacer()
            Text(value).second()
        }
        .padding(.horizontal, 12).frame(minHeight: 46).cardBack()
    }
}
