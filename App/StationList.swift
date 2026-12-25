import SwiftUI
import UIKit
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
        /// Where the finger is on the screen, and where it and the list were at the start.
        var finger: CGFloat
        var start: CGFloat
        var startTop: CGFloat
        var offset: CGFloat = 0
        var target = 0
        var problem: OrderWarning?
    }

    @State private var drag: Drag?
    @State private var frames: [String: CGRect] = [:]
    @State private var page = Page()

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
                    .overlay(alignment: .top) { if let drag, drag.station == station { label(drag) } }
                    .offset(y: drag?.station == station ? drag!.offset : 0)
                    .onGeometryChange(for: CGRect.self) { $0.frame(in: .named("stations")) } action: { frame in
                        // Fixed while dragging, because the marker moves the rows.
                        if drag == nil { frames[station.id] = frame }
                    }
                    // Last, or it has no effect.
                    .zIndex(drag?.station == station ? 1 : 0)
            }
            if let drag, drag.target >= others.count { marker(drag) }
        }
        .coordinateSpace(.named("stations"))
        .background { PageFinder(page: page) }
        .onGeometryChange(for: CGFloat.self) { $0.frame(in: .global).minY } action: { top in
            page.top = top
            follow()
        }
        .sensoryFeedback(.impact(weight: .medium), trigger: drag?.problem) { _, new in new != nil }
        .animation(.snappy(duration: 0.15), value: drag?.target)
        // Above what follows the list on the page.
        .zIndex(drag == nil ? 0 : 1)
        .task(id: drag?.station) {
            // The page scrolls by itself while the finger is near an edge.
            while let drag, !Task.isCancelled {
                page.scroll(finger: drag.finger, start: drag.start)
                try? await Task.sleep(for: .milliseconds(16))
            }
        }
        #if DEBUG
        .onAppear(perform: showDemoDrag)
        #endif
    }

    #if DEBUG
    private func showDemoDrag() {
        guard let name = Demo.requested?.name, name == "dragging" || name == "dragging-poor" else { return }
        Task {
            // Once everything has its place.
            try? await Task.sleep(for: .seconds(0.5))
            let station = open[name == "dragging" ? 1 : 2]
            guard let frame = frames[station.id] else { return }
            let start = page.top + frame.midY
            drag = Drag(station: station, finger: name == "dragging" ? start + 62 : page.top + 30, start: start, startTop: page.top)
            follow()
        }
    }
    #endif

    private var others: [Station] { open.filter { $0 != drag?.station } }

    private func marker(_ drag: Drag) -> some View {
        Line().stroke(style: StrokeStyle(lineWidth: 5, dash: drag.problem == nil ? [] : [10, 6])).frame(height: 5)
            .foregroundStyle(drag.problem == nil ? Paint.blue : Paint.warning)
    }

    /// Moves along on top of the exercise, so that it neither covers it nor hides under the finger.
    private func label(_ drag: Drag) -> some View {
        Text(drag.problem.map { "⚠ Not ideal here. \($0.why)" } ?? "Fine here").size(15, .bold)
            .foregroundStyle(.white)
            .fixedSize(horizontal: false, vertical: true)
            .padding(.horizontal, 12).padding(.vertical, 7)
            .background(drag.problem == nil ? Paint.blue : Paint.warning, in: .rect(cornerRadius: 12))
            .frame(maxWidth: .infinity, alignment: .leading)
            // Without a height of its own, it reaches up from the exercise's top edge.
            .frame(height: 0, alignment: .bottom)
            .offset(y: -6)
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
                if drag == nil { drag = Drag(station: station, finger: 0, start: value.startLocation.y, startTop: page.top) }
                drag?.finger = value.location.y
                follow()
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

extension StationList {
    /// Keeps the exercise under the finger, whether the finger moved or the page did.
    private func follow() {
        guard var new = drag else { return }
        let y = new.finger - page.top
        new.offset = new.finger - new.start + new.startTop - page.top
        new.target = others.firstIndex { other in
            guard let frame = frames[other.id] else { return false }
            return y < frame.minY + min(frame.height, 90) / 2
        } ?? others.count
        new.problem = problem(new.station, new.target)
        if new != drag { drag = new }
    }
}

/// The page that the list is on. Not observed, because it changes all the time while scrolling.
@MainActor
private final class Page {
    /// Where the list starts on the screen.
    var top: CGFloat = 0
    weak var inside: UIView?

    private var scrollView: UIScrollView? {
        var view = inside?.superview
        while let here = view, !(here is UIScrollView) { view = here.superview }
        return view as? UIScrollView
    }

    /// One step toward the edge that the finger is near, faster the closer it is. Not when it has only just started there.
    func scroll(finger: CGFloat, start: CGFloat) {
        guard let scrollView else { return }
        let zone: CGFloat = 90, frame = scrollView.convert(scrollView.bounds, to: nil), inset = scrollView.adjustedContentInset
        let below = finger - (frame.maxY - inset.bottom - zone), above = frame.minY + inset.top + zone - finger
        let step: CGFloat = if below > 0 && finger > start + 10 { min(1, below / zone) * 11 }
            else if above > 0 && finger < start - 10 { min(1, above / zone) * -11 } else { 0 }
        let first = -inset.top, last = max(first, scrollView.contentSize.height + inset.bottom - scrollView.bounds.height)
        let new = min(max(first, scrollView.contentOffset.y + step), last)
        if step != 0 && new != scrollView.contentOffset.y { scrollView.contentOffset.y = new }
    }
}

private struct PageFinder: UIViewRepresentable {
    let page: Page

    func makeUIView(context: Context) -> UIView {
        let view = UIView()
        view.isUserInteractionEnabled = false
        page.inside = view
        return view
    }
    func updateUIView(_ view: UIView, context: Context) { page.inside = view }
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
                DragGesture(minimumDistance: 1, coordinateSpace: .global)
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
