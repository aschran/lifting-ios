import Foundation
import Testing
@testable import WorkoutCore

@MainActor @Suite struct FullWorkouts {
    @Test(arguments: Letter.allCases, [Gym.Hand.phone, .watch])
    func routineWorkout(_ letter: Letter, _ hand: Gym.Hand) throws {
        let gym = try Gym()
        gym.skipTo(letter)
        gym.workout(on: hand)
        #expect(gym.phone.session == nil)
        let saved = try #require(gym.phone.log.workouts.first)
        #expect(saved.workout == letter)
        for rules in Program.slots(on: letter) where !rules.isBonus {
            let sets = try #require(saved[rules.slot]).sets
            #expect(sets.count == rules.sets)
            #expect(sets.allSatisfy { $0.isDone && $0.start != nil && $0.end != nil })
        }
        #expect(gym.phone.nextLetter == letter.next)
        #expect(gym.phone.memory.nextTime == saved.id)
        #expect(gym.phone.memory.leftover.isEmpty)
        #expect(gym.watch.session == nil)
        #expect(gym.watch.justFinished)
    }

    @Test func theWatchFinishesAloneAndCatchesUp() throws {
        let gym = try Gym()
        gym.skipTo(.b)
        gym.phone.start()
        gym.lift()
        gym.linked = false
        while gym.watch.session?.state.current != nil { gym.lift(on: .watch) }
        gym.watch.finish()
        #expect(gym.state.doneCount == 1)
        gym.restartWatch()
        gym.restartPhone()
        gym.linked = true
        gym.sync()
        #expect(gym.phone.session == nil)
        #expect(gym.phone.log.workouts.first?.doneCount == 13)
    }

    @Test func thePhoneFinishesAloneWhenTheWatchDies() throws {
        let gym = try Gym()
        gym.skipTo(.a)
        gym.phone.start()
        gym.lift(on: .watch)
        gym.linked = false
        while gym.phone.session?.state.current != nil { gym.lift() }
        gym.phone.finish()
        #expect(gym.phone.log.workouts.first?.doneCount == 10)
        gym.linked = true
        gym.sync()
        #expect(gym.watch.session == nil)
        #expect(gym.phone.log.workouts.count == 1)
    }

    @Test func theVerdictKeepsUpWithEveryChange() throws {
        let gym = try Gym()
        gym.skipTo(.b)
        gym.phone.start()
        gym.act(.phone, .changedWeight(.benchB, 180))
        while let ref = gym.state.current?.ref {
            gym.lift(left: ref.slot == .row ? 4 : nil)
            for (session, verdict) in [(gym.phone.session!, gym.phone.verdict), (gym.watch.session!, gym.watch.verdict)] {
                #expect(verdict.machineQuestion == session.machineQuestion(now: gym.time))
                #expect(verdict.questions == (session.state.phase == .ended ? session.questions(now: gym.time) : []))
            }
        }
        #expect(gym.phone.verdict.questions.count == 1)
        gym.restartPhone()
        gym.restartWatch()
        #expect(gym.phone.verdict.questions.count == 1 && gym.watch.verdict.questions.count == 1)
        gym.phone.finish()
        #expect(gym.phone.verdict == Verdict(nil, now: gym.time))
    }

    @Test func aRestartInTheMiddleKeepsEverything() throws {
        let gym = try Gym()
        gym.phone.start()
        gym.lift(8)
        gym.lift(7)
        gym.act(.phone, .noted(SetRef(.squat, 2), "Deeper"))
        let before = gym.state
        gym.restartPhone()
        #expect(gym.state == before)
        // While a set is running, too.
        gym.wait(200)
        gym.act(.phone, .started(SetRef(.squat, 3), at: gym.time))
        gym.restartPhone()
        #expect(gym.state.running?.ref == SetRef(.squat, 3))
    }

    @Test func aJournalLineCutShortLosesNothingElse() throws {
        let gym = try Gym()
        gym.phone.start()
        gym.lift()
        let id = gym.state.id
        let url = gym.folder.appending(path: "phone/journals/\(id.uuidString).jsonl")
        let file = try FileHandle(forUpdating: url)
        try file.seekToEnd()
        try file.write(contentsOf: Data("{\"id\":\"half".utf8))
        try file.close()
        gym.restartPhone()
        #expect(gym.state.doneCount == 1)
        gym.lift()
        gym.restartPhone()
        #expect(gym.state.doneCount == 2)
    }

    @Test func theSameSetOnBothDevicesIsOneSetAndTheLaterWins() throws {
        let gym = try Gym()
        gym.phone.start()
        gym.lift()
        gym.linked = false
        gym.wait(150)
        gym.act(.phone, .enteredWithoutStart(SetRef(.squat, 2)))
        gym.log(6, left: 2)
        gym.wait(5)
        gym.act(.watch, .enteredWithoutStart(SetRef(.squat, 2)))
        gym.log(7, left: 1, on: .watch)
        gym.linked = true
        gym.sync()
        #expect(gym.state.doneCount == 2)
        #expect(gym.state.set(SetRef(.squat, 2))?.performance?.reps == 7)
        #expect(gym.state == gym.watch.session?.state)
    }

    @Test func anOldMessageDoesNotUndoANewerOne() throws {
        let gym = try Gym()
        let old = gym.phone.message()
        gym.wait(1)
        gym.skipTo(.c)
        #expect(gym.watch.nextWorkout == "C: lower")
        gym.phone.start()
        gym.wait(1)
        gym.watch.receive(old)
        #expect(gym.watch.nextWorkout == "C: lower")
        #expect(gym.watch.session != nil)
    }

    @Test func aSkipNeverHidesALoggedSet() throws {
        let gym = try Gym()
        gym.phone.start()
        gym.lift()
        gym.linked = false
        gym.lift(5, left: 2, on: .watch)
        gym.act(.phone, .endedEarly(.shortOnTime))
        gym.phone.finish()
        gym.linked = true
        gym.sync()
        let squat = try #require(gym.phone.log.workouts.first?[.squat])
        #expect(squat.sets.count(where: \.isDone) == 2)
    }

    @Test func aForgottenFinishEndsAtTheLastSet() throws {
        let gym = try Gym()
        gym.phone.start()
        while gym.state.current != nil { gym.lift() }
        let last = gym.state.lastEnd!
        gym.wait(29 * 60)
        gym.phone.checkForForgottenWorkout()
        #expect(gym.phone.session != nil)
        gym.wait(2 * 60)
        gym.phone.checkForForgottenWorkout()
        let saved = try #require(gym.phone.log.workouts.first)
        #expect(saved.ended == Stamp(last))
        #expect(saved.endedByItself == true)
    }

    @Test func theWatchGoesOnAfterThePhoneThoughtItWasForgotten() throws {
        let gym = try Gym()
        gym.phone.start()
        gym.lift()
        gym.linked = false
        gym.lift(on: .watch)
        gym.wait(3 * 3600)
        gym.phone.checkForForgottenWorkout()
        #expect(gym.phone.log.workouts.count == 1)
        // The Watch was in use all the while.
        gym.act(.watch, .started(SetRef(.squat, 3), at: gym.time))
        gym.linked = true
        gym.sync()
        #expect(gym.phone.session != nil)
        #expect(gym.phone.log.workouts.isEmpty)
        #expect(gym.state.doneCount == 2)
    }

    @Test func anEmptyForgottenWorkoutGoesAway() throws {
        let gym = try Gym()
        gym.phone.start()
        gym.wait(2 * 3600 + 5)
        gym.phone.checkForForgottenWorkout()
        #expect(gym.phone.session == nil)
        #expect(gym.phone.log.workouts.isEmpty)
        #expect(gym.phone.letter == .a)
    }
}

struct Seeded: RandomNumberGenerator {
    private var state: UInt64
    init(_ seed: UInt64) { state = seed &* 0x9E37_79B9_7F4A_7C15 }
    mutating func next() -> UInt64 {
        state ^= state << 13; state ^= state >> 7; state ^= state << 17
        return state
    }
}
