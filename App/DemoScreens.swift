#if DEBUG
import SwiftUI
import WorkoutCore

/// Every state of the pop-up at its real size, because screenshots can't hold the Dynamic Island open.
struct PopUpGallery: View {
    var body: some View {
        let now = Date.now, end = now.addingTimeInterval(108), start = now.addingTimeInterval(-42)
        func popUp(_ mode: PopUp.Mode, _ title: String = "Bench 185, set 3") -> PopUp {
            PopUp(mode: mode, title: title, target: "8 reps · 2 RIR", saved: "7 reps · 2 RIR", reps: 7, repsLeft: 2)
        }
        let all: [(PopUp, Bool)] = [
            (popUp(.resting(start: start, end: end, isLocked: true)), false), (popUp(.resting(start: start, end: end, isLocked: false)), false),
            (popUp(.resting(start: start, end: now.addingTimeInterval(-5), isLocked: false)), true), (popUp(.lifting(start: start)), false),
            (popUp(.fixing(restEnd: end), "Fix last set"), false),
        ]
        return ScrollView {
            VStack(spacing: 10) {
                ForEach(all.indices, id: \.self) { index in
                    PopUpExpanded(popUp: all[index].0, isOver: all[index].1).padding(14)
                        .frame(width: 371, height: 160).background(PopUpPaint.back, in: .rect(cornerRadius: 40))
                }
                PopUpLockScreen(popUp: all[1].0, isOver: false).background(PopUpPaint.back, in: .rect(cornerRadius: 24)).padding(.horizontal, 12)
            }
        }
        .environment(\.colorScheme, .dark)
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
        case "sheet-hurts": .hurts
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
