import Foundation
import Testing
@testable import WorkoutCore

@MainActor @Suite struct Exceptions {
    func hurt(_ gym: Gym, _ place: Pain.Place, _ response: PainResponse) {
        let line = gym.state[gym.state.current!.ref.slot]!
        gym.act(.phone, .hurt(line.slot, line.exercise, place, response, weight: line.weight))
    }

    // MARK: Pain

    @Test func painNeverEndsTheWorkout() throws {
        for response in [PainResponse.wentLighter, .shorterRange, .switched, .stopped] {
            for place in [Pain.Place.elsewhere, .lowerBack] {
                let gym = try Gym()
                gym.phone.start()
                gym.lift()
                hurt(gym, place, response)
                #expect(gym.state.phase != .ended)
                #expect(gym.state[.facePull]!.isDone == false)
            }
        }
    }

    @Test func switchingUsesTheReplacementsOwnWeightAndRange() throws {
        let gym = try Gym()
        gym.phone.start()
        gym.lift()
        hurt(gym, .lowerBack, .switched)
        let line = gym.state[.squat]!
        #expect(line.exercise == .beltSquat)
        #expect(line.weight == 100)
        #expect(line.usualReps == 12)
        #expect(gym.state.current?.ref == SetRef(.squat, 2))
        #expect(gym.watch.session?.state[.squat]?.exercise == .beltSquat)
        while gym.state.current != nil { gym.lift() }
        #expect(gym.phone.session!.questions(now: gym.time).isEmpty)
        gym.phone.finish()
        let saved = gym.phone.log.workouts[0][.squat]!
        #expect(saved.sets.map(\.exercise) == [.squat, .beltSquat, .beltSquat, .beltSquat])
        // The next workout asks about the back, and squats wait.
        #expect(gym.phone.plan.asksAboutBack)
        gym.skipTo(.a)
        #expect(gym.phone.plan.slots[0].prescription?.exercise == .beltSquat)
    }

    @Test func backPainAnywhereReplacesWhatIsStillToCome() throws {
        let gym = try Gym()
        gym.skipTo(.c)
        gym.phone.start()
        gym.lift()
        hurt(gym, .lowerBack, .shorterRange)
        #expect(gym.state[.legExtension]?.exercise == .legExtension)
        #expect(gym.state[.hipExtension]?.exercise == .hipThrust)
    }

    @Test func backPainInTheLastOfTheThreeLeavesFinishedOnesAlone() throws {
        let gym = try Gym()
        gym.phone.start()
        for _ in 1...4 { gym.lift() }
        hurt(gym, .lowerBack, .wentLighter)
        #expect(gym.state[.squat]?.exercise == .squat)
    }

    @Test func theyHurtTooSkipsBothNowAndNextTime() throws {
        let gym = try Gym()
        gym.phone.start()
        hurt(gym, .lowerBack, .switched)
        hurt(gym, .lowerBack, .stopped)
        #expect(gym.state.current?.ref.slot == .legCurl)
        while gym.state.current != nil { gym.lift() }
        gym.phone.finish()
        gym.skipTo(.a)
        #expect(gym.phone.plan.slots[0].prescription == nil)
        #expect(!gym.phone.order.contains { $0.slots.contains(.squat) })
    }

    @Test func askAboutALighterWeightOnlyWhenItIsNotKnown() throws {
        // Stopped without trying lighter: ask.
        var gym = try Gym()
        gym.skipTo(.b)
        gym.phone.start()
        gym.lift()
        hurt(gym, .elsewhere, .switched)
        while gym.state.current != nil { gym.lift() }
        let questions = gym.phone.session!.questions(now: gym.time)
        #expect(questions == [.pain(.benchB, .bench, hurtAt: 185, switched: true)])
        gym.act(.phone, .answeredPain(.benchB, .bench, .weight(135)))
        gym.phone.finish()
        #expect(gym.phone.nextWeight(.benchB, .bench)?.weight == 135)

        // Carried on lighter without pain: use that.
        gym = try Gym()
        gym.skipTo(.b)
        gym.phone.start()
        gym.lift()
        hurt(gym, .elsewhere, .wentLighter)
        gym.act(.phone, .changedWeight(.benchB, 155))
        while gym.state.current != nil { gym.lift() }
        #expect(gym.phone.session!.questions(now: gym.time).isEmpty)
        gym.phone.finish()
        #expect(gym.phone.nextWeight(.benchB, .bench)?.weight == 155)
        #expect(gym.phone.nextWeight(.benchB, .bench)?.isComingBackFromPain == true)
    }

    @Test func aLighterWeightThatAlsoHurtIsNotFine() throws {
        let gym = try Gym()
        gym.skipTo(.b)
        gym.phone.start()
        gym.lift()
        hurt(gym, .elsewhere, .wentLighter)
        gym.act(.phone, .changedWeight(.benchB, 155))
        gym.lift()
        hurt(gym, .elsewhere, .stopped)
        while gym.state.current != nil { gym.lift() }
        #expect(gym.phone.session!.questions(now: gym.time) == [.pain(.benchB, .bench, hurtAt: 155, switched: false)])
        gym.phone.finish()
        #expect(gym.phone.nextWeight(.benchB, .bench)!.weight! < 155)
    }

    @Test func shorterRangeIsNotALighterWeight() throws {
        let gym = try Gym()
        gym.skipTo(.b)
        gym.phone.start()
        gym.lift()
        hurt(gym, .elsewhere, .shorterRange)
        while gym.state.current != nil { gym.lift() }
        #expect(gym.phone.session!.questions(now: gym.time).isEmpty)
        gym.phone.finish()
        #expect(gym.phone.log.workouts[0][.benchB]?.lighterWeight.first?.feltFine == .notTried)
        #expect(gym.phone.nextWeight(.benchB, .bench)!.weight! <= 185 * 0.95)
    }

    @Test func noQuestionForChinUps() throws {
        let gym = try Gym()
        gym.skipTo(.d)
        gym.phone.start()
        while gym.state.current!.ref.slot != .chinUp { gym.lift() }
        gym.lift()
        hurt(gym, .elsewhere, .stopped)
        while gym.state.current != nil { gym.lift() }
        #expect(gym.phone.session!.questions(now: gym.time).isEmpty)
        gym.phone.finish()
        #expect(gym.phone.nextWeight(.chinUp, .chinUp)?.weight == 0)
    }

    @Test func doingItAfterAllKeepsThePainReport() throws {
        let gym = try Gym()
        gym.phone.start()
        gym.lift()
        hurt(gym, .elsewhere, .stopped)
        #expect(gym.state[.squat]!.isDone)
        gym.act(.phone, .unskipped([SetRef(.squat, 2)]))
        #expect(gym.state.current?.ref == SetRef(.squat, 2))
        #expect(gym.state.hasPain)
        #expect(!gym.state[.squat]!.stopped)
    }

    // MARK: Weight changes

    @Test func aChangedWeightAppliesToRemainingSetsForToday() throws {
        let gym = try Gym()
        gym.skipTo(.b)
        gym.phone.start()
        gym.lift()
        gym.act(.phone, .changedWeight(.benchB, 180))
        gym.lift()
        #expect(gym.state[.benchB]!.doneSets.map(\.set.weight) == [185, 180])
        while gym.state.current != nil { gym.lift() }
        #expect(gym.phone.session!.questions(now: gym.time)
            == [.weight(.benchB, .bench, used: 180, recommended: 185, canBeMissing: false, isComingBack: false)])
        gym.phone.finish()
        #expect(gym.phone.nextWeight(.benchB, .bench)?.weight == 185)
    }

    @Test func keepingAChangedWeight() throws {
        let gym = try Gym()
        gym.skipTo(.b)
        gym.phone.start()
        gym.act(.phone, .changedWeight(.row, 100))
        while gym.state.current != nil { gym.lift(left: 1) }
        gym.act(.phone, .answeredWeight(.row, .row, .keep))
        gym.phone.finish()
        #expect(gym.phone.nextWeight(.row, .row)?.weight == 100)
    }

    @Test func aWeightThatIsNotAvailable() throws {
        let gym = try Gym()
        gym.skipTo(.b)
        gym.phone.start()
        gym.act(.phone, .changedWeight(.row, 105))
        while gym.state.current != nil { gym.lift(left: 1) }
        gym.act(.phone, .answeredWeight(.row, .row, .notAvailable))
        gym.phone.finish()
        #expect(gym.phone.nextWeight(.row, .row)?.weight == 105)
        #expect(gym.phone.log.coach.stepUp(from: 105, in: .row)?.weight == 115)
    }

    @Test func aWeightPickedWhileComingBackFromPainSticks() throws {
        let gym = try Gym()
        gym.skipTo(.b)
        gym.phone.start()
        gym.lift()
        hurt(gym, .elsewhere, .stopped)
        while gym.state.current != nil { gym.lift() }
        gym.phone.finish()
        gym.days(7)
        gym.skipTo(.b)
        let planned = gym.phone.plan.slots[0].prescription!
        #expect(planned.isComingBackFromPain)
        gym.phone.start()
        gym.act(.phone, .changedWeight(.benchB, planned.weight! - 20))
        while gym.state.current != nil { gym.lift() }
        gym.phone.finish()
        #expect(gym.phone.nextWeight(.benchB, .bench)?.weight == planned.weight! - 20)
    }

    // MARK: The next weight on a machine

    func twoGoodRows(_ gym: Gym) {
        for _ in 1...2 {
            gym.skipTo(.b)
            gym.phone.start()
            while let ref = gym.state.current?.ref, ref.slot != .triceps {
                gym.lift(ref.slot == .row ? [12, 11, 11][ref.number - 1] : nil)
            }
            if gym.phone.log.workouts.isEmpty {
                while gym.state.current != nil { gym.lift(9) }
                gym.phone.finish()
                gym.days(7)
            }
        }
    }

    @Test func askRightAfterAMachineIsReadyToGoUp() throws {
        let gym = try Gym()
        twoGoodRows(gym)
        let question = try #require(gym.phone.session!.machineQuestion(now: gym.time))
        #expect(question == MachineQuestion(slot: .row, exercise: .row, above: 110, guess: 115, isGoingUp: true))
        #expect(gym.watch.session!.machineQuestion(now: gym.time) == question)
        gym.act(.watch, .answeredNextWeight(.row, above: 110, guess: 115, real: 120))
        #expect(gym.phone.session!.machineQuestion(now: gym.time) == nil)
        #expect(gym.phone.session!.reply(to: question, now: gym.time) == "Row goes to 120 next time.")
        while gym.state.current != nil { gym.lift(9) }
        gym.phone.finish()
        #expect(gym.phone.nextWeight(.row, .row)?.weight == 120)
    }

    @Test func notBeforeTheLastSet() throws {
        let gym = try Gym()
        gym.skipTo(.b)
        gym.phone.start()
        while gym.state.current!.ref != SetRef(.row, 3) {
            let isRow = gym.state.current!.ref.slot == .row
            gym.lift(left: isRow ? 4 : nil)
            #expect(gym.phone.session!.machineQuestion(now: gym.time) == nil)
        }
        gym.lift(left: 4)
        #expect(gym.phone.session!.machineQuestion(now: gym.time) != nil)
    }

    @Test func aBigJumpIsAnsweredAtOnce() throws {
        let gym = try Gym()
        gym.skipTo(.b)
        gym.phone.start()
        while gym.state.current!.ref.slot != .triceps { gym.lift(left: gym.state.current!.ref.slot == .row ? 4 : nil) }
        let question = try #require(gym.phone.session!.machineQuestion(now: gym.time))
        gym.act(.phone, .answeredNextWeight(.row, above: 110, guess: 115, real: 125))
        #expect(gym.phone.session!.reply(to: question, now: gym.time) == "Big jump. Stay at 110 for now.")
    }

    @Test func theQuestionGoesAwayWhenItNoLongerApplies() throws {
        // A set was wrong.
        var gym = try Gym()
        twoGoodRows(gym)
        gym.act(.phone, .corrected(SetRef(.row, 1), weight: 110, reps: 9, repsLeft: 1))
        #expect(gym.phone.session!.machineQuestion(now: gym.time) == nil)
        #expect(gym.watch.session!.machineQuestion(now: gym.time) == nil)
        // The weight was set by hand.
        gym = try Gym()
        twoGoodRows(gym)
        #expect(gym.phone.setWeight(110, .row, .row) == false)
        #expect(gym.phone.session!.machineQuestion(now: gym.time) == nil)
        #expect(gym.watch.session!.machineQuestion(now: gym.time) == nil)
        // The next exercise is finished.
        gym = try Gym()
        twoGoodRows(gym)
        while gym.state.current != nil { gym.lift(9) }
        #expect(gym.phone.session!.machineQuestion(now: gym.time) == nil)
    }

    @Test func aMachinesWeightIsKeptWhenTheWorkoutIsDeleted() throws {
        let gym = try Gym()
        twoGoodRows(gym)
        gym.act(.phone, .answeredNextWeight(.row, above: 110, guess: 115, real: 120))
        gym.act(.phone, .deleted)
        #expect(gym.phone.session == nil)
        #expect(gym.watch.session == nil)
        #expect(gym.phone.log.workouts.count == 1)
        #expect(gym.phone.log.coach.stepUp(from: 110, in: .row)?.weight == 120)
        #expect(gym.phone.nextWeight(.row, .row)?.weight == 110)
    }

    // MARK: Order

    @Test func poorOrdersWarnButWork() throws {
        let gym = try Gym()
        gym.phone.start()
        let state = gym.state, curls = state.order[1]
        let new = state.order(moving: curls, to: 0)
        #expect(state.orderWarnings(in: new).map(\.mark) == ["After leg curls"])
        #expect(state.orderWarnings(in: state.order(moving: state.order[2], to: 0)).isEmpty)
        #expect(state.warning(ifStarting: curls)?.why == "Tired hamstrings would weaken your squat.")
        gym.act(.phone, .ordered(new))
        #expect(gym.state.current?.ref.slot == .legCurl)
        #expect(gym.state.canPutOrderBack)
        #expect(gym.state.lateMark(for: Station([.squat]))?.mark == "After leg curls")
        gym.act(.phone, .putOrderBack)
        #expect(gym.state.order == state.order)
        #expect(!gym.state.canPutOrderBack)
    }

    @Test func aSetOfAnotherExerciseThenBackToThePlan() throws {
        let gym = try Gym()
        gym.phone.start()
        gym.lift()
        gym.act(.phone, .picked(.facePull))
        #expect(gym.lift() == SetRef(.facePull, 1))
        #expect(gym.state.current?.ref == SetRef(.squat, 2))
        // "This set is face pull set 2" keeps the start time.
        gym.wait(200)
        gym.act(.phone, .started(SetRef(.squat, 2), at: gym.time))
        let start = gym.state.running?.start
        gym.act(.phone, .reassigned(SetRef(.facePull, 2)))
        #expect(gym.state.running == .init(ref: SetRef(.facePull, 2), start: start))
        gym.act(.phone, .undidStart)
        #expect(gym.state.current?.ref == SetRef(.squat, 2))
        gym.act(.phone, .started(SetRef(.squat, 2), at: gym.time))
        gym.act(.phone, .reassigned(SetRef(.facePull, 2)))
        gym.log(12, left: 1)
        #expect(gym.state.set(SetRef(.facePull, 2))?.performance?.start != nil)
        #expect(gym.state.current?.ref == SetRef(.squat, 2))
    }

    @Test func nothingChangesTheExerciseOfARunningSet() throws {
        let gym = try Gym()
        gym.phone.start()
        gym.lift()
        gym.act(.phone, .skipped([SetRef(.squat, 2)], .tooTired))
        gym.wait(200)
        gym.act(.phone, .started(SetRef(.squat, 3), at: gym.time))
        gym.act(.phone, .unskipped([SetRef(.squat, 2)]))
        gym.act(.phone, .ordered(gym.state.order(moving: gym.state.order[2], to: 0)))
        gym.act(.phone, .putOrderBack)
        #expect(gym.state.current?.ref == SetRef(.squat, 3))
        #expect(gym.state.running?.ref == SetRef(.squat, 3))
    }

    // MARK: Skipping and ending

    @Test func endingEarlyCanBeUndone() throws {
        let gym = try Gym()
        gym.skipTo(.d)
        gym.phone.start()
        gym.lift()
        gym.act(.phone, .endedEarly(.tooTired))
        #expect(gym.state.phase == .ended)
        #expect(gym.state.bonusOffer == nil)
        #expect(gym.phone.session!.machineQuestion(now: gym.time) == nil)
        gym.act(.phone, .undidEnd)
        #expect(gym.state.current?.ref == SetRef(.benchD, 2))
        gym.act(.phone, .endedEarly(.tooTired))
        gym.phone.finish()
        #expect(gym.phone.log.workouts[0].endedEarly == .tooTired)
        #expect(gym.phone.nextLetter == .a)
    }

    @Test func skippingEverythingLeavesNothingToSave() throws {
        let gym = try Gym()
        gym.phone.start()
        for station in gym.state.order { gym.act(.phone, .skipped(station.slots.flatMap { slot in (1...4).map { SetRef(slot, $0) } }, .other)) }
        #expect(gym.state.phase == .ended)
        #expect(gym.state.isEmpty)
        gym.act(.phone, .deleted)
        #expect(gym.phone.log.workouts.isEmpty)
        #expect(gym.phone.nextLetter == .a)
    }

    @Test func cutsAreMarkedShortOnTime() throws {
        let gym = try Gym()
        gym.phone.start()
        #expect(gym.state.cuts.map(\.cut) == [.lastSet(.squat), .lastSet(.facePull)])
        gym.act(.phone, .skipped(gym.state.cuts[0].sets, .shortOnTime))
        #expect(gym.state.cuts.map(\.cut) == [.lastSet(.facePull)])
        for _ in 1...3 { gym.lift() }
        #expect(gym.state.current?.ref.slot == .legCurl)
        #expect(gym.state.set(SetRef(.squat, 4))?.skipReason == .shortOnTime)
    }

    // MARK: Leftover questions

    @Test func laterOnTheWatchLeavesQuestionsForThePhone() throws {
        let gym = try Gym()
        gym.skipTo(.b)
        gym.phone.start()
        gym.act(.phone, .changedWeight(.benchB, 180))
        while gym.watch.session?.state.current != nil { gym.lift(on: .watch) }
        #expect(gym.watch.session!.questions(now: gym.time).count == 1)
        gym.watch.finish()
        let id = gym.phone.log.workouts[0].id
        #expect(gym.phone.memory.leftover == [id])
        #expect(gym.phone.log.questions(about: id).count == 1)
        gym.phone.edit(id, .benchB) { $0.setAnswer(.keep, for: .bench) }
        #expect(gym.phone.nextWeight(.benchB, .bench)?.weight == 180)
        // Gone once that workout has been done again.
        gym.days(7)
        gym.skipTo(.b)
        gym.workout()
        #expect(gym.phone.memory.leftover.isEmpty)
    }
}
