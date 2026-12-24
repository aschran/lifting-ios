import Foundation
import Testing
@testable import WorkoutCore

// Two groups, so that they can run side by side.
@MainActor @Suite struct RandomTapping {
    @Test(arguments: 0..<20) func random(_ seed: Int) throws { try tapAtRandom(seed) }
}

@MainActor @Suite struct MoreRandomTapping {
    @Test(arguments: 20..<40) func random(_ seed: Int) throws { try tapAtRandom(seed) }
}

/// Random taps on both devices, with the link going up and down and both apps restarting.
@MainActor
func tapAtRandom(_ seed: Int) throws {
    var random = Seeded(UInt64(seed) + 1)
    let gym = try Gym()
    gym.skipTo(Letter.allCases[seed % 4])
    gym.phone.start()
    var logged: [Gym.Hand: Set<SetRef>] = [.phone: [], .watch: []]
    for _ in 0..<90 {
        let hand: Gym.Hand = Bool.random(using: &random) ? .phone : .watch
        guard let state = gym.seen(hand) else { break }
        gym.wait(Double.random(in: 0...15, using: &random))
        let open = state.lines.flatMap { line in line.unresolved.map { SetRef(line.slot, $0) } }
        switch Int.random(in: 0..<20, using: &random) {
        case 0..<10:
            if state.running != nil {
                let ref = state.running!.ref
                gym.log(Int.random(in: 3...12, using: &random), left: Int.random(in: 0...4, using: &random), on: hand)
                logged[hand]!.insert(ref)
            } else if let current = state.current {
                gym.act(hand, .started(current.ref, at: gym.time))
            }
        case 10: gym.act(hand, .undidStart)
        case 11 where hand == .phone: if let ref = open.randomElement(using: &random) { gym.act(hand, .picked(ref.slot)) }
        case 12 where hand == .phone: if let ref = open.randomElement(using: &random) { gym.act(hand, .skipped([ref], .tooTired)) }
        case 13 where hand == .phone:
            if let line = state.lines.randomElement(using: &random) {
                let responses: [PainResponse] = [.wentLighter, .shorterRange, .switched, .stopped, .afterwards]
                gym.act(hand, .hurt(line.slot, line.exercise, Bool.random(using: &random) ? .elsewhere : .lowerBack,
                                    responses.randomElement(using: &random)!, weight: line.weight))
            }
        case 14 where hand == .phone: gym.act(hand, .ordered(state.order.shuffled(using: &random)))
        case 15 where hand == .phone:
            if let line = state.lines.randomElement(using: &random) { gym.act(hand, .changedWeight(line.slot, line.weight + 5)) }
        case 16: gym.linked.toggle(); gym.sync()
        case 17: hand == .phone ? gym.restartPhone() : gym.restartWatch()
        case 18 where hand == .phone:
            if let slot = state.lines.randomElement(using: &random)?.slot {
                gym.act(hand, .unskipped((1...4).map { SetRef(slot, $0) }))
            }
        default: break
        }
        // Never nothing to do while sets are open.
        if let state = gym.seen(hand), state.current == nil { #expect(state.mainSetsAreDone) }
    }
    gym.linked = true
    gym.sync()
    let state = gym.state
    #expect(state == gym.watch.session?.state)
    for ref in logged[.phone]!.union(logged[.watch]!) { #expect(state.set(ref)?.performance != nil) }

    while gym.phone.session?.state.current != nil { gym.lift() }
    gym.phone.finish()
    let file = try #require(gym.phone.log.workouts.first)
    #expect(file.doneCount == gym.phone.log.workouts[0].exercises.flatMap(\.sets).count(where: \.isDone))
    for ref in logged[.phone]!.union(logged[.watch]!) {
        #expect(file[ref.slot]!.sets.contains { $0.number == ref.number && $0.isDone })
    }
    // The file means the same after reading it back.
    let copy = try JSONDecoder().decode(WorkoutFile.self, from: WorkoutFile.encoder.encode(file))
    #expect(copy == file)
    #expect(gym.phone.nextLetter == file.workout.next)
}

/// Several workouts in a row, with the devices apart for hours and forgotten workouts ending by themselves.
@MainActor @Suite struct LongDropouts {
    @Test(arguments: 1..<13) func noSetIsEverLost(_ seed: Int) throws { try tapForDays(seed) }
}

@MainActor @Suite struct MoreLongDropouts {
    @Test(arguments: 13..<25) func noSetIsEverLost(_ seed: Int) throws { try tapForDays(seed) }
}

@MainActor
func tapForDays(_ seed: Int) throws {
    var random = Seeded(UInt64(seed) &* 7919)
    let gym = try Gym()
    var logged: Set<String> = []
    for _ in 0..<4 {
        if gym.phone.session == nil { gym.phone.start() }
        for _ in 0..<30 {
            let hand: Gym.Hand = Int.random(in: 0..<3, using: &random) == 0 ? .phone : .watch
            switch Int.random(in: 0..<12, using: &random) {
            case 0..<7:
                guard let state = gym.seen(hand), state.current != nil else { continue }
                let ref = gym.lift(on: hand)
                logged.insert("\(state.id) \(ref.slot) \(ref.number)")
            case 7: gym.linked.toggle(); gym.sync()
            case 8: gym.wait(Double.random(in: 600...9000, using: &random))
            case 9: hand == .phone ? gym.phone.checkForForgottenWorkout() : gym.watch.checkForForgottenWorkout()
            case 10: hand == .phone ? gym.restartPhone() : gym.restartWatch()
            default:
                if gym.seen(hand)?.phase == .ended, gym.seen(hand)?.isEmpty == false {
                    hand == .phone ? gym.phone.finish() : gym.watch.finish()
                }
            }
        }
        gym.wait(3 * 3600)
        gym.phone.checkForForgottenWorkout()
        gym.days(1)
    }
    gym.linked = true
    gym.sync()
    gym.sync()
    gym.wait(3 * 3600)
    gym.phone.checkForForgottenWorkout()
    gym.sync()
    #expect(gym.phone.session == nil)
    #expect(gym.watch.session == nil)
    let saved = Set(gym.phone.log.workouts.flatMap { workout in
        workout.exercises.flatMap { line in line.sets.filter(\.isDone).map { "\(workout.id) \(line.slot) \($0.number)" } }
    })
    #expect(logged.subtracting(saved).isEmpty)
    #expect(saved.subtracting(logged).isEmpty)
}
