#if DEBUG
import Foundation
import WorkoutCore

// Made-up workouts for screenshots and tests of the screens. Nothing here is anyone's real data.

private final class DemoKeys: KeyKeeper { var key: String? }

private struct DemoInternet: HTTP {
    func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) { throw URLError(.notConnectedToInternet) }
}

/// A phone and a Watch in one place, with a clock that can jump ahead.
@MainActor
final class DemoGym {
    private(set) var phone: PhoneModel!
    private(set) var watch: WatchModel!
    private let clock = Clock()

    final class Clock { var skew: TimeInterval = 0 }

    static let weights = Settings(startingWeights: [
        .init(.squat, .squat): 225, .init(.squat, .beltSquat): 100, .init(.legCurl, .legCurl): 90, .init(.legCurl, .lyingLegCurl): 70,
        .init(.facePull, .facePull): 30, .init(.benchB, .bench): 185, .init(.benchB, .chestPress): 155, .init(.row, .row): 110,
        .init(.row, .otherRow): 90, .init(.triceps, .triceps): 40, .init(.curl, .curl): 45, .init(.legExtension, .legExtension): 100,
        .init(.hipExtension, .hipThrust): 200, .init(.crunch, .crunch): 80, .init(.benchD, .bench): 170, .init(.chinUp, .chinUp): 15,
        .init(.chinUp, .pulldown): 120, .init(.lateralRaise, .lateralRaise): 40, .init(.calfRaise, .calfRaise): 95,
    ])

    init(_ settings: Settings = weights, isSetUp: Bool = true) {
        let folder = FileManager.default.temporaryDirectory.appending(path: "demo-\(UUID().uuidString)")
        let store = try! FileStore(folder.appending(path: "phone"))
        try! store.save(settings, as: "settings")
        let clock = clock
        clock.skew = -30 * 86400
        phone = PhoneModel(store: store, keys: DemoKeys(), http: DemoInternet(), app: "demo", now: { Date().addingTimeInterval(clock.skew) })
        watch = WatchModel(store: try! FileStore(folder.appending(path: "watch")), now: { Date().addingTimeInterval(clock.skew) })
        if isSetUp {
            phone.finishSetUp()
            phone.photosTaken()
        }
    }

    func sync() { watch.receive(phone.message()) }
    func wait(_ seconds: TimeInterval) { clock.skew += seconds }
    /// Sets the clock to `days` ago at the present time of day.
    func go(daysAgo: Double) { clock.skew = -daysAgo * 86400 }

    var state: WorkoutState { phone.session!.state }

    func warmUp() {
        if case .warmUp = state.phase { phone.perform(.warmedUp(state.current!.ref.slot)) }
    }

    func start() {
        warmUp()
        if case .rest(let rest) = state.phase { wait(max(0, rest.end.timeIntervalSince(phone.now()))) }
        phone.startSet(timed: true)
    }

    func lift(_ reps: Int? = nil, left: Int? = nil) {
        start()
        wait(38)
        let line = state[state.running!.ref.slot]!
        if let reps { phone.draftReps = reps }
        phone.log(repsLeft: left ?? line.now.repsLeft)
    }

    func lift(until slot: Slot) { while let current = state.current, current.ref.slot != slot { lift() } }
    func finishSets() { while state.current != nil { lift() } }

    func workout(_ letter: Letter, daysAgo: Double, _ reps: [Slot: [Int]] = [:]) {
        go(daysAgo: daysAgo)
        phone.choose(letter)
        phone.start()
        while let ref = state.current?.ref {
            lift(reps[ref.slot].map { $0[min(ref.number, $0.count) - 1] })
            wait(20)
        }
        phone.finish()
        phone.closeNextTime()
    }

    /// Two rotations.
    func past() {
        workout(.a, daysAgo: 16, [.squat: [8, 7, 7, 6], .legCurl: [11, 10, 9], .facePull: [14, 12, 11]])
        workout(.b, daysAgo: 14, [.benchB: [8, 7, 7, 6], .row: [12, 11, 10], .triceps: [13, 12, 11], .curl: [11, 10, 10]])
        workout(.c, daysAgo: 12, [.legExtension: [14, 13, 12], .crunch: [13, 12, 11]])
        workout(.d, daysAgo: 10, [.benchD: [10, 9, 8], .chinUp: [9, 8, 7], .lateralRaise: [12, 11, 10]])
        workout(.a, daysAgo: 8, [.squat: [8, 8, 7, 7], .legCurl: [12, 11, 10], .facePull: [15, 13, 12]])
        go(daysAgo: 0)
    }
}

/// One screen, chosen with the launch argument `-demo name`.
@MainActor
final class Demo {
    static let requested: Demo? = {
        let arguments = ProcessInfo.processInfo.arguments
        guard let flag = arguments.firstIndex(of: "-demo"), arguments.indices.contains(flag + 1) else { return nil }
        return Demo(arguments[flag + 1])
    }()

    let name: String
    let gym: DemoGym

    private init(_ name: String) {
        self.name = name
        switch name {
        case let name where name.hasPrefix("first"): gym = DemoGym(Settings(), isSetUp: false)
        case "finding", "watch-finding":
            var settings = DemoGym.weights
            settings.startingWeights[.init(.lateralRaise, .lateralRaise)] = nil
            gym = DemoGym(settings)
        case "today-gentle":
            var settings = DemoGym.weights
            settings.gentleStarts[.triceps] = .init(workouts: 5, sets: 1, repsLeft: 4)
            gym = DemoGym(settings)
        default: gym = DemoGym()
        }
    }

    var model: PhoneModel { gym.phone }

    /// Brings the workout to the point the screen needs.
    func run(_ name: String) {
        let phone = gym.phone!
        func b() {
            gym.past()
            phone.choose(.b)
            phone.start()
        }
        switch name {
        case let name where name.hasPrefix("first"): break
        case "today-lighter":
            gym.workout(.b, daysAgo: 27)
            gym.go(daysAgo: 0)
            phone.choose(.b)
        case "today-gentle": phone.choose(.b)
        case "dragging", "dragging-poor", "dragging-far":
            gym.past()
            phone.choose(name == "dragging" ? .a : .b)
            phone.start()
            for _ in 0..<2 { gym.lift() }
            gym.wait(45)
        case "today-back":
            gym.past()
            phone.choose(.b)
            phone.start()
            phone.perform(.changedWeight(.row, 100))
            gym.finishSets()
            phone.finish()
            phone.closeNextTime()
            phone.reportBackPain(daysAgo: 0)
            phone.choose(.a)
        case "today-photos":
            gym.past()
            gym.go(daysAgo: -100)
        case "order":
            b()
            phone.perform(.ordered(gym.state.order(moving: gym.state.order[2], to: 0)))
        case "warmup", "sheet-station", "sheet-short", "sheet-weight", "sheet-wrong", "sheet-hurts", "sheet-busy", "sheet-skip", "sheet-why", "sheet-end":
            b()
        case "ready":
            b()
            gym.warmUp()
        case "lifting":
            b()
            gym.lift()
            gym.start()
            gym.wait(38)
        case "rest-start", "sheet-set":
            b()
            gym.lift(8)
            gym.lift(7)
        case "rest", "tabs-rest":
            b()
            gym.lift(8)
            gym.lift(7)
            gym.wait(42)
        case "rest-over", "tabs-over":
            b()
            gym.lift(8)
            gym.lift(7)
            gym.wait(155)
        case "island", "island-zero":
            // The last set ended 20 seconds ago by the real clock, or 90.
            gym.past()
            phone.choose(.b)
            gym.go(daysAgo: (name == "island" ? 246 : 316) / 86400)
            phone.start()
            gym.lift(8)
            gym.lift(7)
            gym.go(daysAgo: 0)
        case "long-ready", "long-lifting", "long-rest":
            b()
            phone.perform(.replaced(.benchB))
            if name != "long-ready" { gym.lift(8) }
            if name == "long-lifting" { gym.start() } else { gym.wait(20) }
        case "bodyweight-ready", "bodyweight-rest", "bodyweight-lifting":
            gym.past()
            phone.choose(.c)
            phone.start()
            gym.lift(until: .hipExtension)
            if name == "bodyweight-lifting" { gym.start() }
            if name == "bodyweight-rest" {
                gym.lift()
                gym.wait(20)
            }
        case "picked":
            b()
            gym.lift()
            phone.perform(.picked(.row))
        case "last", "sheet-hurt-after":
            b()
            gym.lift(until: .row)
        case "machine":
            b()
            gym.lift(until: .row)
            for _ in 1...3 { gym.lift(12, left: 3) }
            gym.wait(20)
        case "pair":
            b()
            gym.lift(until: .row)
            for _ in 1...3 { gym.lift(10) }
            gym.lift(13)
            gym.wait(25)
        case "progress":
            for week in 0...6 { gym.workout(.a, daysAgo: Double(65 - 7 * week)) }
            gym.past()
        case "finding":
            gym.go(daysAgo: 0)
            phone.choose(.d)
            phone.start()
            gym.lift(until: .lateralRaise)
            gym.lift(12, left: 4)
            gym.wait(20)
        case "bonus":
            gym.past()
            phone.choose(.d)
            phone.start()
            gym.lift(until: .lateralRaise)
            for _ in 1...3 { gym.lift(10) }
            gym.wait(40)
        case "questions", "sheet-delete":
            b()
            gym.lift()
            phone.perform(.hurt(.benchB, .bench, .elsewhere, .switched, weight: 185))
            gym.lift(until: .row)
            phone.perform(.changedWeight(.row, 100))
            gym.finishSets()
            gym.wait(20)
        case "all-done", "next-time", "sheet-next", "history-detail":
            b()
            gym.finishSets()
            gym.wait(20)
        case "nothing":
            phone.start()
            phone.perform(.skipped(gym.state.lines.flatMap { line in line.unresolved.map { SetRef(line.slot, $0) } }, .other))
        default: gym.past()
        }
        if ["next-time", "sheet-next", "history-detail"].contains(name) {
            phone.finish()
            if name == "history-detail" {
                _ = phone.correct(phone.log.workouts.last!.id, .benchB, 1, weight: 185, reps: 8, repsLeft: 2, note: "Moved my grip in a little.")
                phone.closeNextTime()
            }
        }
    }
}
#endif
