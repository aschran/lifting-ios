#if DEBUG
import SwiftUI
import WorkoutCore

/// Every state of the pop-up at about its real size. A test also holds the real one open.
struct PopUpGallery: View {
    /// "popup", "popup-more" or "popup-locked", because they don't all fit on one picture.
    let page: String

    var body: some View {
        let now = Date.now, end = now.addingTimeInterval(108), start = now.addingTimeInterval(-42)
        func popUp(_ mode: PopUp.Mode, _ title: String = "Bench 185, set 3") -> PopUp {
            PopUp(mode: mode, title: title, target: "8 reps · 2 RIR", saved: "7 reps · 2 RIR", reps: 7, repsLeft: 2)
        }
        let all: [(PopUp, Bool)] = [
            (popUp(.resting(start: start, end: end, isLocked: true)), false), (popUp(.resting(start: start, end: end, isLocked: false)), false),
            (popUp(.resting(start: start, end: now.addingTimeInterval(-5), isLocked: false)), true), (popUp(.lifting(start: start)), false),
            (popUp(.fixing(restEnd: end), "Fix last set"), false), (popUp(.ready, "Chest press 155, set 1"), false),
            (PopUp(mode: .done, title: "All done", target: "Tap to finish", saved: "", reps: 0, repsLeft: 0), false),
        ]
        let shown = page == "popup-locked" ? all.prefix(0) : page == "popup" ? all.prefix(4) : all.suffix(3)
        let long = popUp(.resting(start: start, end: now.addingTimeInterval(-4920), isLocked: false), "Chest press 155, set 4")
        return ScrollView {
            VStack(spacing: 10) {
                ForEach(shown.indices, id: \.self) { index in
                    VStack(spacing: 4) {
                        HStack(spacing: 0) {
                            PopUpHeading(popUp: all[index].0, isOver: all[index].1)
                            Capsule().fill(.gray.opacity(0.3)).frame(width: 126, height: 37)
                            PopUpTime(popUp: all[index].0, isOver: all[index].1)
                        }
                        PopUpExpanded(popUp: all[index].0, isOver: all[index].1)
                    }
                    .padding(.horizontal, 16)
                    .padding(.top, 14)
                    .frame(width: 371, height: 160, alignment: .top).background(PopUpPaint.back, in: .rect(cornerRadius: 40)).clipped()
                }
                if page == "popup-locked" {
                    ForEach([1, 2, 3, 5, 6], id: \.self) { index in locked(all[index].0, all[index].1) }
                    locked(long, true)
                    // The screen has dimmed.
                    locked(all[1].0, false).environment(\.isLuminanceReduced, true)
                    locked(long, true).environment(\.isLuminanceReduced, true)
                }
            }
        }
        .environment(\.colorScheme, .dark)
    }

    private func locked(_ popUp: PopUp, _ isOver: Bool) -> some View {
        PopUpLockScreen(popUp: popUp, isOver: isOver)
            .background(PopUpPaint.back, in: .rect(cornerRadius: 24)).padding(.horizontal, 12)
    }
}

extension Demo {
    func prepare(_ model: PhoneModel) {
        run(name)
        if name.hasPrefix("first"), let step = Int(name.dropFirst(5)) { UserDefaults.standard.set(step, forKey: "firstLaunchStep") }
    }

    var tab: Tab {
        switch name {
        case "history", "history-detail", "tabs-rest", "tabs-over": .history
        case "progress": .progress
        case let name where name.hasPrefix("settings") || name.hasPrefix("log"): .settings
        default: .today
        }
    }

    /// Opens what lies on top of the screen.
    func show(_ host: AppHost) {
        let phone = host.phone
        host.sheet = switch name {
        case "sheet-weight": .weight(.benchB, hurting: nil)
        case "sheet-set": .set(SetRef(.benchB, 1))
        case "sheet-station": .station(gym.state.order[2])
        case "sheet-wrong": .wrong
        case "sheet-hurts": .hurts(nil)
        case "sheet-hurt-after": .hurts(SetRef(.benchB, 4))
        case "sheet-busy": .busy
        case "sheet-skip": .skip
        case "sheet-why": .why(.rest(.benchB))
        case "sheet-short": .shortOnTime
        case "sheet-end": .end
        case "sheet-delete": .delete
        case "sheet-days": .days
        case "sheet-back": .backPain
        case "sheet-earlier": .backEarlier
        case "sheet-weights": .myWeights
        case "sheet-base": .baseWeight(.row, .row)
        case "log": .log
        case "log-disconnect": .disconnect
        case "sheet-next": phone.memory.nextTime.flatMap { id in phone.log.nextTime(after: id).first.map { .nextTime($0, id) } }
        default: nil
        }
        if name == "sheet-advice" { host.reportBack(daysAgo: 7) }
        if name == "history-detail" { host.historyDetail = phone.log.workouts.last?.id }
    }
}
#endif
