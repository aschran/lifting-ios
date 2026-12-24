import Foundation
import Testing
@testable import WorkoutCore

@MainActor @Suite struct Timing {
    func rest(_ gym: Gym) throws -> WorkoutState.Rest {
        guard case .rest(let rest) = gym.state.phase else {
            Issue.record("Not resting: \(gym.state.phase)")
            throw CancellationError()
        }
        return rest
    }

    @Test func restAfterASetAndBuzzes() throws {
        let gym = try Gym()
        gym.phone.start()
        gym.lift()
        let rest = try rest(gym), end = gym.state.lastEnd!
        #expect(rest.end == end + 150)
        #expect(rest.lockedUntil == end + 15)
        #expect(!gym.state.canStart(at: end + 14))
        #expect(gym.state.canStart(at: end + 15))
        #expect(gym.state.buzzes(after: end) == [
            Buzz(at: end + 140, kind: .almost), Buzz(at: end + 150, kind: .restOver), Buzz(at: end + 180, kind: .restReminder),
        ])
        gym.wait(60)
        gym.act(.phone, .started(SetRef(.squat, 2), at: gym.time))
        #expect(gym.state.buzzes(after: gym.time) == [Buzz(at: gym.state.running!.start! + 90, kind: .logReminder)])
    }

    @Test func noTimerBetweenExercises() throws {
        let gym = try Gym()
        gym.phone.start()
        for _ in 1...4 { gym.lift() }
        #expect(gym.state.phase == .ready)
        #expect(gym.state.current?.ref == SetRef(.legCurl, 1))
        #expect(gym.state.buzzes(after: gym.time).isEmpty)
        #expect(gym.state.canStart(at: gym.time))
    }

    @Test func undoKeepsTheRestThatWasCounting() throws {
        let gym = try Gym()
        gym.phone.start()
        gym.lift()
        let before = try rest(gym)
        gym.wait(30)
        gym.act(.phone, .started(SetRef(.squat, 2), at: gym.time))
        gym.wait(5)
        gym.act(.phone, .undidStart)
        #expect(try rest(gym) == before)
    }

    @Test func undoBringsWarmUpsBack() throws {
        let gym = try Gym()
        gym.phone.start()
        guard case .warmUp(let sets) = gym.state.phase else { Issue.record("No warm-up"); return }
        #expect(sets.count == 3)
        gym.act(.phone, .started(SetRef(.squat, 1), at: gym.time))
        gym.act(.phone, .undidStart)
        #expect(gym.state.phase == .warmUp(sets))
        gym.act(.phone, .warmedUp(.squat))
        #expect(gym.state.phase == .ready)
    }

    @Test func tricepsAndCurlsTakeTurns() throws {
        let gym = try Gym()
        gym.skipTo(.b)
        gym.phone.start()
        while gym.state.current!.ref.slot != .triceps { gym.lift() }
        #expect(gym.state.phase == .ready)
        var order: [SetRef] = []
        for index in 0..<6 {
            order.append(gym.lift())
            if index < 5 { #expect(try rest(gym).end == gym.state.lastEnd! + 60) }
        }
        #expect(order.map(\.slot) == [.triceps, .curl, .triceps, .curl, .triceps, .curl])
        #expect(gym.state.phase == .ended)
    }

    @Test func tricepsAloneRestLonger() throws {
        let gym = try Gym()
        gym.skipTo(.b)
        gym.phone.cutToday(.exercise(.curl))
        gym.phone.start()
        while gym.state.current!.ref.slot != .triceps { gym.lift() }
        gym.lift()
        #expect(gym.state.current?.ref == SetRef(.triceps, 2))
        #expect(try rest(gym).end == gym.state.lastEnd! + 90)
    }

    @Test func comingBackToAnExercise() throws {
        let gym = try Gym()
        gym.phone.start()
        gym.lift()
        let squatEnd = gym.state.lastEnd!
        gym.act(.phone, .picked(.facePull))
        // The first set of another exercise needs no timer, and Start works at once.
        #expect(gym.state.phase == .ready)
        #expect(gym.state.canStart(at: gym.time))
        gym.lift()
        #expect(gym.state.current?.ref == SetRef(.squat, 2))
        #expect(try rest(gym).end == max(squatEnd + 150, gym.state.lastEnd! + 60))
        // Long after the squats' own rest, a minute after the other set still counts.
        gym.wait(300)
        gym.act(.phone, .picked(.facePull))
        gym.lift()
        #expect(try rest(gym).end == gym.state.lastEnd! + 60)
    }

    @Test func bonusLateralRaiseRestsQuietly() throws {
        let gym = try Gym()
        gym.skipTo(.d)
        gym.phone.start()
        while gym.state.current != nil { gym.lift() }
        #expect(gym.state.phase == .ended)
        #expect(gym.state.bonusOffer == Station([.lateralRaise], isBonusSet: true))
        let quiet = try #require(gym.state.bonusRest)
        #expect(quiet.isQuiet && quiet.end == gym.state.lastEnd! + 90)
        gym.act(.phone, .startedBonus(gym.state.bonusOffer!))
        #expect(gym.state.current?.ref == SetRef(.lateralRaise, 4))
        #expect(try rest(gym).isQuiet)
        #expect(gym.state.canStart(at: gym.time))
        #expect(gym.state.buzzes(after: gym.time).isEmpty)
        gym.lift()
        #expect(gym.state.phase == .ended)
        #expect(gym.state.bonusOffer == nil)
        gym.phone.finish()
        // Never affects weight changes.
        let saved = gym.phone.log.workouts[0]
        #expect(saved[.lateralRaise]?.sets.last?.bonus == true)
        guard case .workout(let judged) = saved.entries[0] else { return }
        #expect(judged.sets.count { $0.slot == .lateralRaise } == 3)
    }

    @Test func calfRaisesAreOfferedAtTheEndOrInTurn() throws {
        let gym = try Gym()
        gym.skipTo(.c)
        gym.phone.start()
        #expect(gym.state.order.last?.slots == [.calfRaise])
        let calves = gym.state.order.last!
        gym.act(.phone, .ordered(gym.state.order(moving: calves, to: 0)))
        #expect(gym.state.current?.ref.slot == .calfRaise)
        gym.lift()
        gym.act(.phone, .ordered(gym.state.order(moving: calves, to: 3)))
        while gym.state.current != nil { gym.lift() }
        #expect(gym.state.mainSetsAreDone)
        #expect(gym.state.phase == .ended)
        #expect(gym.state.bonusOffer == calves)
        #expect(gym.state.doneCount == 10)
    }

    @Test func theRowWarmsUpOnlyWhenFirst() throws {
        let gym = try Gym()
        gym.skipTo(.b)
        gym.phone.start()
        let row = gym.state.order[1]
        gym.act(.phone, .ordered(gym.state.order(doingFirst: row)))
        guard case .warmUp(let sets) = gym.state.phase else { Issue.record("No warm-up"); return }
        #expect(sets.count == 1)
        gym.act(.phone, .putOrderBack)
        gym.act(.phone, .ordered(gym.state.order(moving: row, to: 1)))
        gym.act(.phone, .picked(.benchB))
        gym.lift()
        gym.act(.phone, .picked(.row))
        #expect(gym.state.phase == .ready)
    }

    @Test func theFinishTimeIsPlausible() throws {
        let gym = try Gym()
        for (letter, expected) in [(Letter.a, 30.0...50), (.b, 35...55), (.c, 22...40), (.d, 28...45)] {
            gym.skipTo(letter)
            let minutes = Pace().remaining(gym.phone.preview, now: gym.time) / 60
            #expect(expected.contains(minutes), "\(letter): \(minutes)")
        }
        gym.skipTo(.b)
        let preview = gym.phone.preview
        #expect(preview.cuts.map(\.cut) == [.exercise(.curl), .lastSet(.benchB)])
        for cut in preview.cuts {
            #expect((2...7).contains(Pace().minutesSaved(preview, skipping: cut.sets, now: gym.time)))
        }
    }

    @Test func measuredTimesAreUsedAfterAFewWorkouts() throws {
        let gym = try Gym()
        gym.workout()
        let pace = Pace(gym.phone.log.workouts)
        #expect(abs(pace.set(.squat) - 41) < 2)
        #expect(pace.set(.bench) == Pace.usualSet)
    }
}
