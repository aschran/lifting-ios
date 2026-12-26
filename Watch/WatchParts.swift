import SwiftUI
import WorkoutCore

enum Paint {
    static let button = Color(red: 0x2a / 255, green: 0x2b / 255, blue: 0x2f / 255)
    static let go = Color(red: 0x3d / 255, green: 0xdc / 255, blue: 0x84 / 255)
    static let onGo = Color(red: 0, green: 0x23 / 255, blue: 0x0f / 255)
    static let rest = Color(red: 0x5b / 255, green: 0x8c / 255, blue: 1)
    static let finished = Color(red: 0xb9 / 255, green: 0xa5 / 255, blue: 1)
    static let target = Color(red: 0xc4 / 255, green: 0xd4 / 255, blue: 1)
    static let outline = Color(red: 0x8f / 255, green: 0xb0 / 255, blue: 1)
    static let second = Color(red: 0xa7 / 255, green: 0xab / 255, blue: 0xb3 / 255)
}

/// Everything is placed as on the design's 208 × 248 canvas, and scaled to the real screen.
struct Canvas208<Content: View>: View {
    /// Without a value that changes, SwiftUI thinks that nothing did, and every clock on it stands still.
    let now: Date
    @ViewBuilder let content: () -> Content

    var body: some View {
        GeometryReader { screen in
            let scale = min(screen.size.width / 208, screen.size.height / 248)
            ZStack(alignment: .topLeading) {
                // Fixes the corner everything else is placed from.
                Color.clear.frame(width: 208, height: 248)
                content()
            }
            .frame(width: 208, height: 248, alignment: .topLeading)
                .scaleEffect(scale)
                .frame(width: screen.size.width, height: screen.size.height)
        }
        .ignoresSafeArea()
        .background(.black)
    }
}

extension View {
    /// Centered on a line whose text baseline is at `y`.
    func at(_ y: CGFloat, x: CGFloat = 104, width: CGFloat = 188) -> some View {
        lineLimit(1).minimumScaleFactor(0.6).frame(width: width)
            .alignmentGuide(.top) { $0[.firstTextBaseline] - y }
            .alignmentGuide(.leading) { $0.width / 2 - x }
    }

    /// From the left, with the baseline at `y`.
    func at(left x: CGFloat, _ y: CGFloat, width: CGFloat = 100) -> some View {
        lineLimit(1).minimumScaleFactor(0.6).frame(width: width, alignment: .leading)
            .alignmentGuide(.top) { $0[.firstTextBaseline] - y }
            .alignmentGuide(.leading) { _ in -x }
    }

    func box(_ x: CGFloat, _ y: CGFloat, _ width: CGFloat, _ height: CGFloat) -> some View {
        frame(width: width, height: height)
            .alignmentGuide(.top) { _ in -y }
            .alignmentGuide(.leading) { _ in -x }
    }
}

struct Words: View {
    let text: String
    let size: CGFloat
    var color = Color.white
    var weight = Font.Weight.semibold

    init(_ text: String, _ size: CGFloat, _ color: Color = .white, _ weight: Font.Weight = .semibold) {
        self.text = text
        self.size = size
        self.color = color
        self.weight = weight
    }

    var body: some View { Text(text).font(.system(size: size, weight: weight)).monospacedDigit().foregroundStyle(color) }
}

/// The two places for full-width buttons. Start and Next are always at the bottom.
struct WatchButton: View {
    enum Place { case upper, lower }
    let title: String
    let place: Place
    var isGo = false
    var isOff = false
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: place == .lower ? 19 : 18, weight: .bold))
                .foregroundStyle(isGo ? Paint.onGo : .white)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(isGo ? Paint.go : Paint.button, in: .capsule)
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .opacity(isOff ? 0.4 : 1)
        .disabled(isOff)
        .box(24, place == .lower ? 184 : 137, 160, place == .lower ? 44 : 42)
    }
}

/// Around the edge. It leaves a gap for the time of day, which watchOS always shows in the corner. The line starts
/// right after that gap, goes all the way around to it, and empties from its end as the rest runs out.
struct Ring: View {
    /// From 0 to 1.
    let full: Double
    let color: Color
    /// Where the gap is, as shares of the way around.
    private static let gap = (from: 0.095, to: 0.145)

    var body: some View {
        ZStack {
            part(1, Paint.button)
            part(full, color)
        }
        .frame(width: 208, height: 248)
        .accessibilityHidden(true)
    }

    private func part(_ full: Double, _ color: Color) -> some View {
        // The path itself starts at the top, a little before the gap.
        let end = Self.gap.to + max(0, full) * (1 - Self.gap.to + Self.gap.from)
        return ZStack {
            if full > 0 { Edge().trim(from: Self.gap.to, to: min(1, end)).stroke(color, style: Self.line) }
            if end > 1 { Edge().trim(from: 0, to: end - 1).stroke(color, style: Self.line) }
        }
    }

    private static let line = StrokeStyle(lineWidth: 8, lineCap: .round)

    private struct Edge: Shape {
        func path(in rect: CGRect) -> Path {
            Path { path in
                path.move(to: CGPoint(x: 104, y: 7))
                path.addArc(tangent1End: CGPoint(x: 201, y: 7), tangent2End: CGPoint(x: 201, y: 50), radius: 43)
                path.addArc(tangent1End: CGPoint(x: 201, y: 241), tangent2End: CGPoint(x: 158, y: 241), radius: 43)
                path.addArc(tangent1End: CGPoint(x: 7, y: 241), tangent2End: CGPoint(x: 7, y: 198), radius: 43)
                path.addArc(tangent1End: CGPoint(x: 7, y: 7), tangent2End: CGPoint(x: 50, y: 7), radius: 43)
                path.closeSubpath()
            }
        }
    }
}

struct HeartRate: View {
    @Environment(WatchHost.self) private var host

    var body: some View {
        if let rate = host.isDemo ? 118 : host.recorder.heartRate {
            Text("\(Text("♥").foregroundStyle(.red)) \(rate)").foregroundStyle(Paint.second)
                .font(.system(size: 15, weight: .semibold)).monospacedDigit()
                .accessibilityLabel("Heart rate \(rate)")
                .at(left: 28, 31)
        }
    }
}

struct Corner: View {
    let text: String
    var body: some View { Words(text, text.count > 10 ? 13 : 15, Paint.second).at(left: 28, 31, width: 92) }
}

/// RIR in two rows of large buttons.
struct RepsLeftGrid: View {
    let target: Int?
    var isTarget = true
    let choose: (Int) -> Void
    private static let places: [(CGFloat, CGFloat)] = [(11, 108), (75, 108), (139, 108), (75, 175), (139, 175)]

    var body: some View {
        ForEach(0..<5) { left in
            Button { choose(left) } label: {
                Text(repsLeftLabel(left)).font(.system(size: 26, weight: .bold))
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(Paint.button, in: .rect(cornerRadius: 24))
                    .overlay { if left == target { RoundedRectangle(cornerRadius: 24).strokeBorder(Paint.outline, lineWidth: 4) } }
                    .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("\(left == 4 ? "4 or more" : "\(left)") reps in reserve" + (left == target ? (isTarget ? ", target" : ", logged") : ""))
            .box(Self.places[left].0, Self.places[left].1, 58, 62)
        }
    }
}

/// Bottom left, beside the RIR buttons.
struct SmallButton<Label: View>: View {
    let name: String
    let action: () -> Void
    @ViewBuilder let label: () -> Label

    var body: some View {
        Button(action: action) {
            label().frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(Paint.button, in: .rect(cornerRadius: 16)).contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(name)
        .box(14, 182, 52, 48)
    }
}

struct UndoIcon: Shape {
    func path(in rect: CGRect) -> Path {
        Path { path in
            path.addLines([CGPoint(x: 9, y: 14), CGPoint(x: 4, y: 9), CGPoint(x: 9, y: 4)])
            path.move(to: CGPoint(x: 4, y: 9))
            path.addLine(to: CGPoint(x: 14.5, y: 9))
            path.addArc(center: CGPoint(x: 14.5, y: 14.5), radius: 5.5, startAngle: .degrees(-90), endAngle: .degrees(90), clockwise: false)
            path.addLine(to: CGPoint(x: 11, y: 20))
        }
        .applying(CGAffineTransform(scaleX: rect.width / 24, y: rect.height / 24))
    }
}

func watchClock(until end: Date, now: Date) -> String {
    let left = Int(end.timeIntervalSince(now).rounded(.up))
    return (left < 0 ? "+" : "") + watchMinutes(abs(left))
}

func watchMinutes(_ seconds: Int) -> String { "\(seconds / 60):" + (seconds % 60 < 10 ? "0" : "") + "\(seconds % 60)" }
