import SwiftUI

extension Color {
    init(hex: UInt32) {
        self.init(red: Double(hex >> 16 & 0xff) / 255, green: Double(hex >> 8 & 0xff) / 255, blue: Double(hex & 0xff) / 255)
    }
}

enum Paint {
    static let background = Color(hex: 0xeef0f4)
    static let card = Color.white
    static let panel = Color(hex: 0xf3f5f9)
    static let button = Color(hex: 0xd9dfe9)
    static let panelButton = Color(hex: 0xdbe0ea)
    static let text = Color(hex: 0x101216)
    static let second = Color(hex: 0x5b616c)
    static let line = Color(hex: 0xe1e4ea)
    static let green = Color(hex: 0x0a7d48)
    static let blue = Color(hex: 0x1f56f0)
    static let target = Color(hex: 0x1743c4)
    static let targetBack = Color(hex: 0xe7edff)
    static let warning = Color(hex: 0xa34700)
    static let delete = Color(hex: 0xb3261e)
}

/// A size in points that follows the person's text size setting.
private struct Sized: ViewModifier {
    @ScaledMetric private var size: CGFloat
    private let weight: Font.Weight

    init(_ size: CGFloat, _ weight: Font.Weight) {
        _size = ScaledMetric(wrappedValue: size, relativeTo: size > 30 ? .largeTitle : .body)
        self.weight = weight
    }

    func body(content: Content) -> some View { content.font(.system(size: size, weight: weight)) }
}

extension View {
    func size(_ size: CGFloat, _ weight: Font.Weight = .regular) -> some View { modifier(Sized(size, weight)) }
    func second() -> some View { foregroundStyle(Paint.second) }
    func cardBack(_ color: Color = Paint.card, radius: CGFloat = 14) -> some View {
        background(color, in: .rect(cornerRadius: radius))
    }
}

/// Every button with a background.
struct PadStyle: ButtonStyle {
    enum Look { case neutral, inPanel, go, selected, delete }
    var look = Look.neutral
    var height: CGFloat = 46
    var isWide = true
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .multilineTextAlignment(.center)
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .frame(minWidth: 46, maxWidth: isWide ? .infinity : nil, minHeight: height)
            .foregroundStyle(look == .neutral || look == .inPanel ? Paint.text : .white)
            .background(color, in: .rect(cornerRadius: 13))
            .contentShape(.rect)
            .opacity(isEnabled ? 1 : 0.4)
            .brightness(configuration.isPressed ? -0.07 : 0)
    }

    private var color: Color {
        switch look {
        case .neutral: Paint.button
        case .inPanel: Paint.panelButton
        case .go: Paint.green
        case .selected: Paint.blue
        case .delete: Paint.delete
        }
    }
}

struct Pad: View {
    let title: String
    var detail: String?
    var look = PadStyle.Look.neutral
    var height: CGFloat = 46
    var textSize: CGFloat = 16
    let action: () -> Void

    init(_ title: String, detail: String? = nil, look: PadStyle.Look = .neutral, height: CGFloat = 46,
         textSize: CGFloat = 16, action: @escaping () -> Void) {
        self.title = title
        self.detail = detail
        self.look = look
        self.height = height
        self.textSize = textSize
        self.action = action
    }

    /// The main button of a screen.
    static func big(_ title: String, look: PadStyle.Look = .go, action: @escaping () -> Void) -> Pad {
        Pad(title, look: look, height: 64, textSize: 19, action: action)
    }

    var body: some View {
        Button(action: action) {
            VStack(spacing: 2) {
                Text(title).size(textSize, .semibold)
                if let detail {
                    Text(detail).size(14).foregroundStyle(look == .neutral || look == .inPanel ? Paint.second : .white)
                }
            }
        }
        .buttonStyle(PadStyle(look: look, height: height))
    }
}

/// An underlined link with a full-size tap area.
struct TextLink: View {
    let title: String
    var icon: LineIcon.Kind?
    let action: () -> Void

    init(_ title: String, icon: LineIcon.Kind? = nil, action: @escaping () -> Void) {
        self.title = title
        self.icon = icon
        self.action = action
    }

    var body: some View {
        Button(action: action) {
            HStack(spacing: 5) {
                if let icon { LineIcon(icon, size: 20) }
                Text(title).size(16).underline()
            }
            .second()
            .padding(.horizontal, 2)
            .frame(minWidth: 44, minHeight: 44)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
    }
}

/// Choices of which one is selected.
struct Choices<Value: Hashable>: View {
    let options: [(Value, String)]
    let selected: Value?
    let choose: (Value) -> Void

    var body: some View {
        Flow(spacing: 8) {
            ForEach(options, id: \.0) { value, title in
                Button { choose(value) } label: { Text(title).size(16, .semibold) }
                    .buttonStyle(PadStyle(look: value == selected ? .selected : .inPanel, height: 44, isWide: false))
                    .accessibilityAddTraits(value == selected ? .isSelected : [])
            }
        }
    }
}

/// Rows that wrap.
struct Flow: Layout {
    var spacing: CGFloat = 8

    private func rows(_ width: CGFloat, _ subviews: Subviews) -> (frames: [CGRect], height: CGFloat) {
        var frames: [CGRect] = [], x: CGFloat = 0, y: CGFloat = 0, rowHeight: CGFloat = 0
        for view in subviews {
            var size = view.sizeThatFits(.unspecified)
            if size.width > width { size = view.sizeThatFits(ProposedViewSize(width: width, height: nil)) }
            if x > 0 && x + size.width > width {
                x = 0
                y += rowHeight + spacing
                rowHeight = 0
            }
            frames.append(CGRect(origin: CGPoint(x: x, y: y), size: size))
            x += size.width + spacing
            rowHeight = max(rowHeight, size.height)
        }
        return (frames, y + rowHeight)
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.width ?? .infinity
        let result = rows(width, subviews)
        return CGSize(width: proposal.width ?? result.frames.map(\.maxX).max() ?? 0, height: result.height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        for (view, frame) in zip(subviews, rows(bounds.width, subviews).frames) {
            view.place(at: CGPoint(x: bounds.minX + frame.minX, y: bounds.minY + frame.minY), proposal: ProposedViewSize(frame.size))
        }
    }
}

/// Thin, rounded line icons, drawn in a 24-point box.
struct LineIcon: View {
    enum Kind { case today, history, progress, settings, undo, handle }
    let kind: Kind
    var size: CGFloat = 24

    init(_ kind: Kind, size: CGFloat = 24) {
        self.kind = kind
        self.size = size
    }

    var body: some View {
        Outline(kind: kind)
            .stroke(style: StrokeStyle(lineWidth: size / 12, lineCap: .round, lineJoin: .round))
            .frame(width: size, height: size)
            .accessibilityHidden(true)
    }

    private struct Outline: Shape {
        let kind: Kind

        func path(in rect: CGRect) -> Path {
            var path = Path()
            func line(_ points: (CGFloat, CGFloat)...) {
                path.addLines(points.map { CGPoint(x: $0.0, y: $0.1) })
            }
            switch kind {
            case .today:
                line((3, 9), (3, 15)); line((6, 6), (6, 18)); line((18, 6), (18, 18)); line((21, 9), (21, 15)); line((6, 12), (18, 12))
            case .history:
                path.addRect(CGRect(x: 4, y: 6, width: 16, height: 14))
                line((4, 10), (20, 10)); line((8, 3), (8, 7)); line((16, 3), (16, 7))
            case .progress:
                line((4, 19), (20, 19)); line((5, 15), (10, 10), (14, 13), (19, 6))
            case .settings:
                line((4, 7), (13, 7)); line((17, 7), (20, 7)); line((4, 17), (7, 17)); line((11, 17), (20, 17))
                path.addEllipse(in: CGRect(x: 13, y: 5, width: 4, height: 4))
                path.addEllipse(in: CGRect(x: 7, y: 15, width: 4, height: 4))
            case .undo:
                line((9, 14), (4, 9), (9, 4))
                path.move(to: CGPoint(x: 4, y: 9))
                path.addLine(to: CGPoint(x: 14.5, y: 9))
                path.addArc(center: CGPoint(x: 14.5, y: 14.5), radius: 5.5, startAngle: .degrees(-90), endAngle: .degrees(90), clockwise: false)
                path.addLine(to: CGPoint(x: 11, y: 20))
            case .handle:
                line((5, 7), (19, 7)); line((5, 12), (19, 12)); line((5, 17), (19, 17))
            }
            return path.applying(CGAffineTransform(scaleX: rect.width / 24, y: rect.height / 24))
        }
    }
}

/// − value +
struct PlusMinus<Value: View>: View {
    let noun: String
    let change: (Int) -> Void
    @ViewBuilder let value: () -> Value

    var body: some View {
        HStack {
            button("minus", -1).accessibilityLabel("Less \(noun)")
            Spacer(minLength: 4)
            value()
            Spacer(minLength: 4)
            button("plus", 1).accessibilityLabel("More \(noun)")
        }
    }

    private func button(_ icon: String, _ step: Int) -> some View {
        Button { change(step) } label: { Image(systemName: icon).size(20, .semibold).frame(width: 40) }
            .buttonStyle(PadStyle(look: .inPanel, height: 50, isWide: false))
            .buttonRepeatBehavior(.enabled)
    }
}

/// Shown on the screen and on whatever sheet covers it.
struct Toast: View {
    @Environment(AppHost.self) private var host

    var body: some View {
        ZStack {
            if let text = host.toast {
                Text(text).size(16, .semibold).foregroundStyle(.white)
                    .padding(.horizontal, 18).padding(.vertical, 11)
                    .background(Color(hex: 0x0b0b0b), in: .rect(cornerRadius: 22))
                    .padding(.horizontal, 16).padding(.top, 8)
                    .transition(.move(edge: .top).combined(with: .opacity))
            }
        }
        .animation(.snappy(duration: 0.25), value: host.toast)
        .allowsHitTesting(false)
    }
}

/// "1:48", or "+0:05" once time is up.
func clockText(until end: Date, now: Date) -> String {
    let left = Int(end.timeIntervalSince(now).rounded(.up))
    return (left < 0 ? "+" : "") + minutes(abs(left))
}

func clockText(since start: Date, now: Date) -> String { minutes(max(0, Int(now.timeIntervalSince(start)))) }

private func minutes(_ seconds: Int) -> String { "\(seconds / 60):" + (seconds % 60 < 10 ? "0" : "") + "\(seconds % 60)" }

/// Redraws once a second, exactly when a clock that counts from `anchor` changes.
struct Ticking<Content: View>: View {
    var anchor: Date
    @ViewBuilder let content: () -> Content

    var body: some View {
        TimelineView(.periodic(from: anchor.addingTimeInterval(-3600), by: 1)) { _ in content() }
    }
}

extension View {
    /// The page under a title: background, margins and spacing.
    func page() -> some View {
        frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 14)
            .padding(.top, 14)
            .padding(.bottom, 24)
    }
}
