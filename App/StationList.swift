import SwiftUI
import WorkoutCore

/// A list of exercises that can be dragged into another order by their handles. Poor places can be used,
/// but look different and say why.
struct StationList<Row: View>: View {
    /// Finished ones, which stay on top.
    let done: [Station]
    let open: [Station]
    let canDrag: Bool
    let name: (Station) -> String
    /// What is wrong with an order, about the exercise being moved.
    let problem: (Station, Int) -> OrderWarning?
    let move: (Station, Int) -> Void
    @ViewBuilder let row: (Station, DragHandle?) -> Row

    private struct Drag: Equatable {
        var station: Station
        var offset: CGFloat
        var target: Int
        var problem: OrderWarning?
    }

    @State private var drag: Drag?
    @State private var frames: [String: CGRect] = [:]

    var body: some View {
        VStack(spacing: 8) {
            ForEach(done) { row($0, nil) }
            ForEach(open) { station in
                if let drag, drag.station != station, others.firstIndex(of: station) == drag.target { marker(drag) }
                row(station, canDrag ? handle(station) : nil)
                    .overlay {
                        if drag?.station == station {
                            RoundedRectangle(cornerRadius: 14).strokeBorder(
                                drag?.problem == nil ? Paint.blue : Paint.warning,
                                style: StrokeStyle(lineWidth: 3, dash: drag?.problem == nil ? [] : [7, 5]))
                        }
                    }
                    .shadow(color: .black.opacity(drag?.station == station ? 0.25 : 0), radius: 12, y: 8)
                    .offset(y: drag?.station == station ? drag!.offset : 0)
                    .zIndex(drag?.station == station ? 1 : 0)
                    .onGeometryChange(for: CGRect.self) { $0.frame(in: .named("stations")) } action: { frame in
                        // Fixed while dragging, because the marker moves the rows.
                        if drag == nil { frames[station.id] = frame }
                    }
            }
            if let drag, drag.target >= others.count { marker(drag) }
        }
        .coordinateSpace(.named("stations"))
        .sensoryFeedback(.impact(weight: .medium), trigger: drag?.problem) { _, new in new != nil }
        .animation(.snappy(duration: 0.15), value: drag?.target)
    }

    private var others: [Station] { open.filter { $0 != drag?.station } }

    private func marker(_ drag: Drag) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Line().stroke(style: StrokeStyle(lineWidth: 5, dash: drag.problem == nil ? [] : [10, 6])).frame(height: 5)
            Text(drag.problem.map { "⚠ Not ideal here. \($0.why)" } ?? "Fine here").size(15, .bold)
        }
        .foregroundStyle(drag.problem == nil ? Paint.blue : Paint.warning)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private struct Line: Shape {
        func path(in rect: CGRect) -> Path {
            Path { path in
                path.move(to: CGPoint(x: 0, y: rect.midY))
                path.addLine(to: CGPoint(x: rect.maxX, y: rect.midY))
            }
        }
    }

    private func handle(_ station: Station) -> DragHandle {
        DragHandle(
            name: name(station),
            changed: { value in
                let others = open.filter { $0 != station }
                let place = others.firstIndex { other in
                    guard let frame = frames[other.id] else { return false }
                    return value.location.y < frame.minY + min(frame.height, 90) / 2
                } ?? others.count
                drag = Drag(station: station, offset: value.translation.height, target: place, problem: problem(station, place))
            },
            ended: {
                guard let drag else { return }
                self.drag = nil
                move(drag.station, drag.target)
            },
            step: { step in
                guard let place = open.firstIndex(of: station), open.indices.contains(place + step) else { return }
                move(station, place + step)
            })
    }
}

/// The three lines. Only these move an exercise, so scrolling can't.
struct DragHandle: View {
    let name: String
    let changed: (DragGesture.Value) -> Void
    let ended: () -> Void
    let step: (Int) -> Void
    @GestureState private var isDragging = false

    var body: some View {
        LineIcon(.handle, size: 22)
            .second()
            .frame(width: 44, height: 44)
            .contentShape(.rect)
            .highPriorityGesture(
                DragGesture(minimumDistance: 1, coordinateSpace: .named("stations"))
                    .updating($isDragging) { _, dragging, _ in dragging = true }
                    .onChanged(changed)
            )
            // Also when the system takes the touch away.
            .onChange(of: isDragging) { was, now in if was && !now { ended() } }
            .accessibilityElement()
            .accessibilityLabel("Reorder \(name)")
            .accessibilityAction(named: "Move up") { step(-1) }
            .accessibilityAction(named: "Move down") { step(1) }
    }
}

/// "Triceps + curl", "Bonus: calf raise"
func title(_ station: Station, _ state: WorkoutState) -> String {
    let names = station.slots.compactMap { state[$0]?.exercise }
    guard let first = names.first else { return "" }
    if names.count > 1 { return "\(first.title) + \(names[1].inSentence)" }
    return station.isBonus ? "Bonus: \(first.inSentence)" : first.title
}

/// "185 lb, 4 sets", "3 sets each"
func summary(_ station: Station, _ state: WorkoutState) -> String {
    let lines = station.slots.compactMap { state[$0] }
    guard let first = lines.first else { return "" }
    func planned(_ line: WorkoutState.Line) -> Int { station.isBonusSet ? line.bonusSets : line.setsPlanned }
    if lines.count > 1 {
        let (a, b) = (planned(first), planned(lines[1]))
        if a == b { return "\(count(a)) each" }
        return b == 0 ? "\(count(a)), no \(lines[1].exercise.inSentence)" : "\(a) and \(count(b))"
    }
    return "\(first.isFinding ? "Find weight" : first.exercise.label(first.weight)), \(count(planned(first)))"
}
