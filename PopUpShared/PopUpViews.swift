import AppIntents
import SwiftUI
import WorkoutCore

enum PopUpPaint {
    static let back = Color(red: 0x0b / 255, green: 0x0b / 255, blue: 0x0b / 255)
    static let button = Color(red: 0x2c / 255, green: 0x2f / 255, blue: 0x35 / 255)
    static let second = Color(red: 0xb5 / 255, green: 0xb9 / 255, blue: 0xc0 / 255)
    static let go = Color(red: 0x3d / 255, green: 0xdc / 255, blue: 0x84 / 255)
    static let onGo = Color(red: 0, green: 0x23 / 255, blue: 0x0f / 255)
    static let outline = Color(red: 0x8f / 255, green: 0xb0 / 255, blue: 1)
}

extension PopUp {
    func shortLabel(isOver: Bool) -> String {
        switch mode {
        case .resting where isOver: "Over"
        case .ready: "Next"
        case .resting, .fixing: "Rest"
        case .lifting: "Set"
        case .done: "Done"
        }
    }
}

/// Counts by itself, without the app running.
struct PopUpClock: View {
    let popUp: PopUp
    let isOver: Bool
    var side = TextAlignment.trailing
    /// The phone is locked and its screen dimmed. Then iOS writes some timers out in words, which don't fit.
    @Environment(\.isLuminanceReduced) private var isDimmed

    var body: some View {
        Group {
            switch popUp.mode {
            case .resting(let start, let end, _): rest(start, end)
            case .fixing(let end): if let end { rest(.now, end) }
            case .lifting(let start): if let start { since(start) } else { Text("–") }
            case .ready: Image(systemName: "chevron.right")
            case .done: Image(systemName: "checkmark")
            }
        }
        .monospacedDigit()
        .fontWeight(.bold)
        .multilineTextAlignment(side)
        .lineLimit(1)
        .minimumScaleFactor(0.5)
    }

    private func since(_ start: Date) -> Text { Text(timerInterval: start...start.addingTimeInterval(86400), countsDown: false) }

    @ViewBuilder private func rest(_ start: Date, _ end: Date) -> some View {
        if isOver || end <= .now {
            Text("+\(since(end))").foregroundStyle(PopUpPaint.go)
        } else if isDimmed {
            Text(timerInterval: min(start, end)...end, countsDown: true)
        } else {
            // Goes on counting up after zero, even if nothing redraws this then.
            Text(end, style: .timer)
        }
    }
}

struct PopUpLockScreen: View {
    let popUp: PopUp
    let isOver: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(popUp.title).fontWeight(.bold)
                Spacer()
                Text(popUp.shortLabel(isOver: isOver)).foregroundStyle(PopUpPaint.second)
            }
            HStack(alignment: .firstTextBaseline) {
                PopUpClock(popUp: popUp, isOver: isOver, side: .leading).font(.system(size: 34))
                Spacer()
                Text(popUp.mode == .done ? popUp.target : "◎ \(popUp.target)").font(.system(size: 18, weight: .bold)).fixedSize()
            }
        }
        .foregroundStyle(.white)
        .padding(16)
    }
}

extension PopUp {
    /// For 15 seconds after a set, while Start doesn't work yet.
    /// "Bench 185" and "Set 3". The second one is empty for "Fix last set" and "All done".
    fileprivate var exercise: String { title.components(separatedBy: ", ")[0] }
    fileprivate var setName: String {
        let name = title.components(separatedBy: ", ").dropFirst().joined()
        return name.prefix(1).uppercased() + name.dropFirst()
    }
    fileprivate func isSaving(_ isOver: Bool) -> Bool { if case .resting(_, _, true) = mode { !isOver } else { false } }
}

/// The system cuts off whatever lies in the round corners.
private let corner: CGFloat = 11

/// Left of the camera: the exercise. The set is on the line below, where there is more room.
struct PopUpHeading: View {
    let popUp: PopUp
    let isOver: Bool

    var body: some View {
        let text = popUp.isSaving(isOver) ? (popUp.saved.isEmpty ? "Set skipped" : "Set saved")
            : popUp.exercise
        Text(text).font(.system(size: 15, weight: .bold)).foregroundStyle(.white)
            .lineLimit(1).minimumScaleFactor(0.7)
            .frame(maxWidth: .infinity, alignment: .leading).padding(.leading, corner)
            .accessibilityLabel(popUp.isSaving(isOver) ? text : popUp.title)
    }
}

/// Right of the camera.
struct PopUpTime: View {
    let popUp: PopUp
    let isOver: Bool

    var body: some View {
        HStack(spacing: 4) {
            if case .resting = popUp.mode { Text(popUp.shortLabel(isOver: isOver)) }
            if popUp.mode != .ready && popUp.mode != .done {
                PopUpClock(popUp: popUp, isOver: isOver).frame(width: 52, alignment: .trailing)
            }
        }
        .font(.system(size: 15)).foregroundStyle(.white).lineLimit(1).minimumScaleFactor(0.7)
        .frame(maxWidth: .infinity, alignment: .trailing).padding(.trailing, corner)
    }
}

/// Everything below the camera, at most 98 points high.
struct PopUpExpanded: View {
    let popUp: PopUp
    let isOver: Bool

    var body: some View {
        VStack(spacing: 8) {
            switch popUp.mode {
            case .resting where popUp.isSaving(isOver):
                line(popUp.saved.isEmpty ? " " : "✓ \(popUp.saved)").foregroundStyle(PopUpPaint.second)
                row {
                    if popUp.saved.isEmpty { Color.clear } else { PopUpPad("Fix last set", FixLastSetIntent(), side: .leading) }
                } right: {
                    PopUpPad("Start early", StartSetIntent(), side: .trailing).opacity(0.4)
                }
            case .resting:
                target
                row {
                    if isOver { PopUpPad("Already did it", AlreadyDidIntent(), side: .leading) } else { Color.clear }
                } right: {
                    PopUpPad(isOver ? "Start set" : "Start early", StartSetIntent(), side: .trailing, isGo: isOver)
                }
            case .ready:
                target
                row {
                    PopUpPad("Already did it", AlreadyDidIntent(), side: .leading)
                } right: {
                    PopUpPad("Start set", StartSetIntent(), side: .trailing, isGo: true)
                }
            case .lifting, .fixing: entry
            case .done: line(popUp.target)
            }
        }
        .foregroundStyle(.white)
    }

    private var target: some View {
        line("\(popUp.setName)  ◎ \(popUp.target)").fontWeight(.bold)
    }

    private func line(_ text: String) -> some View {
        Text(text).font(.system(size: 20)).frame(maxWidth: .infinity, alignment: .leading).lineLimit(1).minimumScaleFactor(0.7)
    }

    private func row(@ViewBuilder left: () -> some View, @ViewBuilder right: () -> some View) -> some View {
        let (left, right) = (left(), right())
        return GeometryReader { space in
            HStack(spacing: 8) {
                left.frame(width: max(0, space.size.width - 8) * 0.4)
                right.frame(width: max(0, space.size.width - 8) * 0.6)
            }
        }
        .frame(height: 52)
    }

    private var entry: some View {
        VStack(spacing: 8) {
            HStack {
                Text(popUp.setName.isEmpty ? "Reps" : "\(popUp.setName) reps").foregroundStyle(PopUpPaint.second).lineLimit(1).minimumScaleFactor(0.7)
                Spacer()
                Button(intent: ChangeRepsIntent(-1)) { sign("minus") }.accessibilityLabel("Fewer reps")
                Text("\(popUp.reps)").font(.system(size: 28, weight: .bold)).monospacedDigit().frame(minWidth: 36)
                    .accessibilityLabel("\(popUp.reps) reps")
                Button(intent: ChangeRepsIntent(1)) { sign("plus") }.accessibilityLabel("More reps")
            }
            .buttonStyle(.plain)
            HStack(spacing: 6) {
                ForEach(0..<5) { left in
                    Button(intent: RepsLeftIntent(left)) {
                        Text(repsLeftLabel(left)).font(.system(size: 20, weight: .semibold))
                            .frame(maxWidth: .infinity).frame(height: 46)
                            .background(PopUpPaint.button, in: outline(left))
                            .overlay {
                                if left == popUp.repsLeft {
                                    outline(left).strokeBorder(PopUpPaint.outline, lineWidth: 3)
                                }
                            }
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("\(left == 4 ? "4 or more" : "\(left)") reps in reserve"
                        + (left == popUp.repsLeft ? ", target" : ""))
                }
            }
        }
    }

    private func outline(_ left: Int) -> UnevenRoundedRectangle { pad(left == 0 ? .leading : left == 4 ? .trailing : nil) }

    private func sign(_ name: String) -> some View {
        Image(systemName: name).font(.system(size: 20, weight: .semibold)).frame(width: 64, height: 44)
            .background(PopUpPaint.button, in: .rect(cornerRadius: 13))
    }
}

/// Rounder in the corner of the pop-up.
private func pad(_ side: HorizontalEdge?) -> UnevenRoundedRectangle {
    UnevenRoundedRectangle(topLeadingRadius: 14, bottomLeadingRadius: side == .leading ? 26 : 14,
                           bottomTrailingRadius: side == .trailing ? 26 : 14, topTrailingRadius: 14)
}

private struct PopUpPad<Intent: LiveActivityIntent>: View {
    let title: String
    let intent: Intent
    let side: HorizontalEdge
    let isGo: Bool

    init(_ title: String, _ intent: Intent, side: HorizontalEdge, isGo: Bool = false) {
        self.title = title
        self.intent = intent
        self.side = side
        self.isGo = isGo
    }

    var body: some View {
        Button(intent: intent) {
            Text(title).fontWeight(.semibold).lineLimit(1).minimumScaleFactor(0.7)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .foregroundStyle(isGo ? PopUpPaint.onGo : .white)
                .background(isGo ? PopUpPaint.go : PopUpPaint.button, in: pad(side))
        }
        .buttonStyle(.plain)
    }
}
