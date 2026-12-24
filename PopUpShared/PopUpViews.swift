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
    var shortLabel: String {
        switch mode {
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

    var body: some View {
        Group {
            switch popUp.mode {
            case .resting(let start, let end, _): rest(start, end)
            case .fixing(let end): if let end { rest(.now, end) }
            case .lifting(let start): if let start { Text(start, style: .timer) } else { Text("–") }
            case .ready: Image(systemName: "chevron.right")
            case .done: Image(systemName: "checkmark")
            }
        }
        .monospacedDigit()
        .fontWeight(.bold)
        .multilineTextAlignment(.trailing)
    }

    @ViewBuilder private func rest(_ start: Date, _ end: Date) -> some View {
        if isOver || end <= .now {
            Text("+\(Text(end, style: .timer))").foregroundStyle(PopUpPaint.go)
        } else {
            Text(timerInterval: min(start, end)...end, countsDown: true)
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
                Text(popUp.shortLabel).foregroundStyle(PopUpPaint.second)
            }
            HStack(alignment: .firstTextBaseline) {
                PopUpClock(popUp: popUp, isOver: isOver).font(.system(size: 34)).multilineTextAlignment(.leading)
                Spacer()
                Text(popUp.mode == .done ? popUp.target : "◎ \(popUp.target)").font(.system(size: 18, weight: .bold))
            }
        }
        .foregroundStyle(.white)
        .padding(16)
    }
}

/// Fits in 160 points.
struct PopUpExpanded: View {
    let popUp: PopUp
    let isOver: Bool

    var body: some View {
        VStack(spacing: 8) {
            switch popUp.mode {
            case .resting(_, _, let isLocked) where isLocked && !isOver:
                top(popUp.saved.isEmpty ? "Set skipped" : "Set saved", prefix: "Rest")
                line(popUp.saved.isEmpty ? " " : "✓ \(popUp.saved)").foregroundStyle(PopUpPaint.second)
                row {
                    if popUp.saved.isEmpty { Color.clear } else { PopUpPad("Fix last set", FixLastSetIntent()) }
                } right: {
                    PopUpPad("Start early", StartSetIntent()).opacity(0.4)
                }
            case .resting:
                top(popUp.title, prefix: isOver ? "Over" : "Rest")
                target
                row {
                    if isOver { PopUpPad("Already did it", AlreadyDidIntent()) } else { Color.clear }
                } right: {
                    PopUpPad(isOver ? "Start set" : "Start early", StartSetIntent(), isGo: isOver)
                }
            case .ready:
                top(popUp.title, prefix: "")
                target
                row { PopUpPad("Already did it", AlreadyDidIntent()) } right: { PopUpPad("Start set", StartSetIntent(), isGo: true) }
            case .lifting: entry
            case .fixing: entry
            case .done:
                top(popUp.title, prefix: "")
                line(popUp.target)
            }
        }
        .foregroundStyle(.white)
        .frame(maxHeight: .infinity, alignment: .top)
    }

    private var target: some View {
        line("◎ \(popUp.target)").fontWeight(.bold)
    }

    private func line(_ text: String) -> some View {
        Text(text).font(.system(size: 20)).frame(maxWidth: .infinity, alignment: .leading).lineLimit(1).minimumScaleFactor(0.7)
    }

    private func top(_ title: String, prefix: String) -> some View {
        HStack(spacing: 5) {
            Text(title).fontWeight(.bold).lineLimit(1).minimumScaleFactor(0.7)
            Spacer()
            Text(prefix)
            if popUp.mode != .ready && popUp.mode != .done {
                PopUpClock(popUp: popUp, isOver: isOver).frame(width: 58, alignment: .trailing)
            }
        }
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
            top(popUp.title, prefix: "")
            HStack {
                Text("Reps").foregroundStyle(PopUpPaint.second)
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
                            .background(PopUpPaint.button, in: .rect(cornerRadius: 14))
                            .overlay {
                                if left == popUp.repsLeft {
                                    RoundedRectangle(cornerRadius: 14).strokeBorder(PopUpPaint.outline, lineWidth: 3)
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

    private func sign(_ name: String) -> some View {
        Image(systemName: name).font(.system(size: 20, weight: .semibold)).frame(width: 64, height: 44)
            .background(PopUpPaint.button, in: .rect(cornerRadius: 13))
    }
}

private struct PopUpPad<Intent: LiveActivityIntent>: View {
    let title: String
    let intent: Intent
    let isGo: Bool

    init(_ title: String, _ intent: Intent, isGo: Bool = false) {
        self.title = title
        self.intent = intent
        self.isGo = isGo
    }

    var body: some View {
        Button(intent: intent) {
            Text(title).fontWeight(.semibold).lineLimit(1).minimumScaleFactor(0.7)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .foregroundStyle(isGo ? PopUpPaint.onGo : .white)
                .background(isGo ? PopUpPaint.go : PopUpPaint.button, in: .rect(cornerRadius: 13))
        }
        .buttonStyle(.plain)
    }
}
