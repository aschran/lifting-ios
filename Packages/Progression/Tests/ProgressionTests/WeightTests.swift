import Testing
@testable import Progression

@Suite struct GoingUp {
    @Test func theProgramsExample() {
        var bench = Weekly(.benchB, at: 120)
        bench.did(8, 7, 6, 6)
        #expect(bench.next == 120)
        #expect(bench.reason.contains("One more like it"))
        bench.did(8, 7, 6, 6)
        #expect(bench.next == 125)
        #expect(bench.reason == "Up from 120 lb to 125 lb: two good workouts in a row.")
    }

    @Test(arguments: [
        [7, 7, 7, 7],  // first set short of the top
        [8, 7, 6, 5],  // another set at the bottom
    ])
    func repsThatAreNotGoodEnough(reps: [Int]) {
        var bench = Weekly(.benchB, at: 120)
        for _ in 1...4 { bench.add(sets(.benchB, at: 120, reps)) }
        #expect(bench.next == 120)
    }

    @Test func onlyTheLastSetMayEndOneRepCloser() {
        var fine = Weekly(.benchB, at: 120)
        for _ in 1...2 { fine.did(8, 7, 6, 6, left: [2, 2, 2, 1]) }
        #expect(fine.next == 125)

        var early = Weekly(.benchB, at: 120)
        for _ in 1...2 { early.did(8, 7, 6, 6, left: [2, 2, 1, 2]) }
        #expect(early.next == 120)

        var tooClose = Weekly(.benchB, at: 120)
        for _ in 1...2 { tooClose.did(8, 7, 6, 6, left: [2, 2, 2, 0]) }
        #expect(tooClose.next == 120)
    }

    @Test func threeOfFourSetsOrTwoOfThreeAreEnough() {
        var bench = Weekly(.benchB, at: 120)
        for _ in 1...2 { bench.did(8, 7, 6) }
        #expect(bench.next == 125)
        var row = Weekly(.row, at: 100)
        for _ in 1...2 { row.did(12, 10) }
        #expect(row.next == 105)
    }

    @Test func aWorkoutThatIsNotGoodRestartsTheCount() {
        var bench = Weekly(.benchB, at: 120)
        bench.did(8, 7, 6, 6)
        bench.did(7, 7, 6, 6)
        bench.did(8, 7, 6, 6)
        #expect(bench.next == 120)
        bench.did(8, 7, 6, 6)
        #expect(bench.next == 125)
    }

    @Test func farTooEasyGoesUpAtOnce() {
        var row = Weekly(.row, at: 100)
        row.did(12, 12, 12, left: 3)
        #expect(row.next == 105)
        #expect(row.reason.contains("far too easy"))
    }

    @Test func farTooEasyNeedsEverySetAtTheTopWithThreeLeft() {
        var short = Weekly(.row, at: 100)
        short.did(12, 12, 11, left: 3)
        #expect(short.next == 100)
        var closer = Weekly(.row, at: 100)
        closer.did(12, 12, 12, left: [3, 3, 2])
        #expect(closer.next == 100)
    }

    @Test func farTooEasyDoesNotApplyToSquatsOrBigSteps() {
        var squat = Weekly(.squat, at: 200)
        squat.did(8, 8, 8, 8, left: 4)
        #expect(squat.next == 200)
        var row = Weekly(.row, at: 60)
        row.did(12, 12, 12, left: 4)
        #expect(row.next == 60)
    }

    @Test func stepsForChinUps() {
        var chins = Weekly(.chinUp, at: 20)
        for _ in 1...2 { chins.did(10, 8, 7) }
        #expect(chins.next == 22.5)
        #expect(chins.reason.contains("+20 lb to +22.5 lb"))
    }

    @Test func theHeaviestWeightStays() {
        var row = Weekly(.row, at: 100, settings: Settings(weights: [.row: Weights([90, 95, 100])]))
        for _ in 1...3 { row.did(12, 10, 10) }
        #expect(row.next == 100)
        #expect(row.reason.contains("heaviest"))
    }

    @Test func bonusSetsNeverAffectTheWeight() {
        var raises = Weekly(.lateralRaise, at: 100)
        for _ in 1...2 { raises.did(12, 10, 10, 3, left: [1, 1, 1, nil]) }
        #expect(raises.next == 105)
    }

    @Test func benchDaysHaveSeparateWeights() {
        var bench = Weekly(.benchB, at: 120)
        bench.settings.startingWeights[.init(.benchD, .bench)] = 110
        for _ in 1...2 { bench.did(8, 7, 6, 6) }
        #expect(bench.coach.plan(for: .benchD, on: bench.day).prescription?.weight == 110)
    }
}

@Suite struct BigSteps {
    /// 60 to 70 is a big step.
    func row() -> Weekly { Weekly(.row, at: 60, settings: Settings(weights: [.row: Weights([50, 60, 70, 80])])) }

    @Test func needsEveryOtherSetWithinOneRepOfTheTop() {
        var short = row()
        for _ in 1...3 { short.did(12, 11, 10) }
        #expect(short.next == 60)
        var good = row()
        for _ in 1...2 { good.did(12, 11, 11) }
        #expect(good.next == 70)
    }

    @Test func repsMayBeTwoBelowTheRangeForFourWorkouts() {
        var row = row()
        for _ in 1...2 { row.did(12, 11, 11) }
        for _ in 1...4 {
            row.did(6, 6, 6)
            #expect(row.next == 70)
        }
        row.did(6, 6, 6)
        #expect(row.next == 70)
        row.did(6, 6, 6)
        #expect(row.next == 60)
    }

    @Test func threeBelowIsStillTooHeavy() {
        var row = row()
        for _ in 1...2 { row.did(12, 11, 11) }
        row.did(5, 6, 6)
        #expect(row.next == 60)
    }

    @Test func fivePercentIsNotBigAndChinUpsNeverAre() {
        #expect(!Weights(every: 5, from: 5).stepIsBig(from: 100))
        #expect(Weights(every: 5, from: 5).stepIsBig(from: 95))
        var chins = Weekly(.chinUp, at: 5)
        for _ in 1...2 { chins.did(10, 7, 7) }
        #expect(chins.next == 7.5)
    }
}

@Suite struct GoingDown {
    @Test func tooHeavyRightAfterGoingUpReturnsToTheOldWeight() {
        var bench = Weekly(.benchB, at: 120)
        for _ in 1...2 { bench.did(8, 7, 6, 6) }
        bench.did(6, 5, 4, 4)
        #expect(bench.next == 120)
        #expect(bench.reason == "Back to 120 lb: 125 lb was too heavy the first time.")
    }

    @Test func otherwiseItTakesTwoInARow() {
        var bench = Weekly(.benchB, at: 120)
        bench.did(4, 6, 6, 6)
        #expect(bench.next == 120)
        bench.did(6, 6, 6, 6)
        bench.did(4, 6, 6, 6)
        #expect(bench.next == 120)
        bench.did(6, 6, 4, 4)
        #expect(bench.next == 110)  // 115 is only 4% lighter
    }

    @Test func oneLaterSetBelowTheRangeIsNotTooHeavy() {
        var bench = Weekly(.benchB, at: 120)
        for _ in 1...3 { bench.did(6, 6, 5, 4) }
        #expect(bench.next == 120)
    }

    @Test func chinUpsDropASmallStepThenUseThePulldown() {
        var chins = Weekly(.chinUp, at: 2.5)
        for _ in 1...2 { chins.did(5, 5, 5) }
        #expect(chins.next == 0)
        #expect(chins.reason.contains("bodyweight"))
        for _ in 1...2 { chins.did(5, 5, 5) }
        #expect(chins.plan.prescription?.exercise == .pulldown)
        #expect(chins.plan.change!.contains("too hard"))
        chins.add(sets(.chinUp, at: 0, [8, 7, 7]))
        #expect(chins.plan.prescription?.exercise == .chinUp)
    }

    @Test func hipExtensionsDropAllAddedWeightThenUseHipThrusts() {
        var hips = Weekly(.hipExtension, at: 30)
        hips.log.append(.weightSet(start, .hipExtension, .hipExtension, 30))
        hips.did(9, 9, 9)
        for _ in 1...2 { hips.did(7, 7, 7) }
        #expect(hips.next == 0)
        for _ in 1...2 { hips.did(7, 7, 7) }
        #expect(hips.plan.prescription?.exercise == .hipThrust)
    }

    @Test func nothingLighter() {
        var row = Weekly(.row, at: 5)
        for _ in 1...2 { row.did(5, 5, 5) }
        #expect(row.next == 5)
        #expect(row.reason.contains("nothing lighter"))
    }
}

@Suite struct WorkoutsThatDoNotCount {
    @Test func tooFewSetsNeitherBreakNorAdd() {
        var bench = Weekly(.benchB, at: 120)
        bench.did(8, 7, 6, 6)
        bench.did(8, 7)
        #expect(bench.next == 120)
        #expect(bench.reason.contains("fewer than 3 sets"))
        bench.did(8, 7, 6, 6)
        #expect(bench.next == 125)
    }

    @Test func missingRepsLeft() {
        var bench = Weekly(.benchB, at: 120)
        bench.did(8, 7, 6, 6)
        bench.did(8, 7, 6, 6, left: [2, 2, nil, 2])
        #expect(bench.next == 120)
        #expect(bench.reason.contains("weren't logged"))
        bench.did(8, 7, 6, 6)
        #expect(bench.next == 125)
    }

    /// Too heavy still counts after stopping early, going lighter partway or a blank.
    @Test func tooHeavyIsNeverHidden() {
        let stopped = sets(.benchB, at: 120, [4])
        let wentLighter = sets(.benchB, at: 120, [4]) + sets(.benchB, at: 100, [8, 8, 8])
        let laterSets = sets(.benchB, at: 120, [6, 4, 4]) + sets(.benchB, at: 100, [8])
        let blank = sets(.benchB, at: 120, [4, 4, 4, 4], left: [0, nil, 0, 0])
        for tooHeavy in [stopped, wentLighter, laterSets, blank] {
            var bench = Weekly(.benchB, at: 120)
            bench.add(tooHeavy)
            #expect(bench.next == 120)
            bench.add(tooHeavy)
            #expect(bench.next == 110)
        }
        var afterGoingUp = Weekly(.benchB, at: 120)
        for _ in 1...2 { afterGoingUp.did(8, 7, 6, 6) }
        afterGoingUp.add(sets(.benchB, at: 125, [4]))
        #expect(afterGoingUp.next == 120)
    }

    @Test func oneLowSetAtTheEndOrALighterWeightIsNotTooHeavy() {
        let oneLow = sets(.benchB, at: 120, [6, 4]) + sets(.benchB, at: 100, [8, 8])
        let lowWhenLighter = sets(.benchB, at: 120, [6]) + sets(.benchB, at: 100, [4, 4, 4])
        for sets in [oneLow, lowWhenLighter] {
            var bench = Weekly(.benchB, at: 120)
            for _ in 1...3 { bench.add(sets) }
            #expect(bench.next == 120)
        }
    }

    @Test func weightChangedPartway() {
        var bench = Weekly(.benchB, at: 120)
        bench.did(8, 7, 6, 6)
        bench.add(sets(.benchB, at: 120, [8, 8]) + sets(.benchB, at: 110, [8, 8]))
        #expect(bench.next == 120)
        bench.did(8, 7, 6, 6)
        #expect(bench.next == 125)
    }

    @Test func skippingTheExerciseChangesNothing() {
        var bench = Weekly(.benchB, at: 120)
        bench.did(8, 7, 6, 6)
        bench.add([])
        bench.did(8, 7, 6, 6)
        #expect(bench.next == 125)
    }

    @Test func aPoorResultAfterBreakingAFixedOrder() {
        let curls = sets(.curl, at: 30, [10, 10, 10])
        var row = Weekly(.row, at: 100)
        row.did(12, 10, 10)
        row.add(curls + sets(.row, at: 100, [7, 7, 7]))
        #expect(row.next == 100)
        #expect(row.reason.contains("should follow"))
        row.did(12, 10, 10)
        #expect(row.next == 105)
    }

    @Test func aGoodResultAfterBreakingAFixedOrderCounts() {
        var row = Weekly(.row, at: 100)
        for _ in 1...2 { row.add(sets(.curl, at: 30, [10]) + sets(.row, at: 100, [12, 10, 10])) }
        #expect(row.next == 105)
    }

    /// One set of each exercise in turn, as when equipment is busy.
    func mixed(_ exercises: [LoggedSet]...) -> [LoggedSet] {
        (0..<exercises.map(\.count).max()!).flatMap { turn in
            exercises.compactMap { turn < $0.count ? $0[turn] : nil }
        }
    }

    @Test func mixingSetsChangesNothingWithoutAFixedOrder() {
        let settings = Settings(startingWeights: [
            .init(.benchD, .bench): 120, .init(.chinUp, .chinUp): 20, .init(.lateralRaise, .lateralRaise): 100,
        ])
        let bench = sets(.benchD, at: 120, [10, 8, 8]), chins = sets(.chinUp, at: 20, [5, 5, 5])
        let raises = sets(.lateralRaise, at: 100, [12, 10, 10, 3])  // the fourth is a bonus
        func plans(_ sets: [LoggedSet]) -> [SlotPlan] {
            let log = [0, 7].map { LogEntry.workout(Workout(start + $0, .d, sets: sets)) }
            return Coach(settings: settings, log: log).plan(on: start + 14, letter: .d).slots
        }
        let inOrder = plans(bench + chins + raises)
        #expect(plans(mixed(bench, chins, raises)) == inOrder)
        #expect(plans(mixed(raises, bench, chins)) == inOrder)
        #expect(inOrder.map { $0.prescription!.weight! } == [125, 17.5, 105])
        #expect(inOrder[2].prescription?.nextWeightQuestion == .init(above: 100, guess: 105))
    }

    @Test func mixingSetsInAFixedOrder() {
        let curls = sets(.legCurl, at: 80, [10, 10, 10])
        func squat(_ reps: [Int], curlsAfter position: Int) -> Double? {
            var squat = Weekly(.squat, at: 200)
            for _ in 1...2 {
                var all = sets(.squat, at: 200, reps)
                all.insert(contentsOf: curls, at: position)
                squat.add(all)
            }
            return squat.next
        }
        #expect(squat([8, 7, 6, 6], curlsAfter: 2) == 205)  // a good result counts
        #expect(squat([4, 4, 4, 4], curlsAfter: 3) == 200)  // a poor one doesn't
        #expect(squat([4, 4, 4, 4], curlsAfter: 4) == 190)  // unless every normal set came first
    }

    @Test func aPoorResultOutOfOrderDoesNotEndTheSlowStart() {
        var hips = Weekly(.hipExtension, at: nil)
        for _ in 1...3 { hips.did(12, 12, 12, left: 4) }
        #expect(hips.next == 10)
        hips.add(sets(.crunch, at: 100, [12]) + sets(.hipExtension, at: 10, [9, 8, 8], left: 1))
        #expect(hips.next == 10)
        hips.did(12, 12, 12, left: 4)
        #expect(hips.next == 20)  // still adding weight after each workout
    }

    @Test func allowedSwapsCountAsNormal() {
        var bench = Weekly(.benchB, at: 120)
        for _ in 1...2 { bench.add(sets(.row, at: 100, [10, 10, 10]) + sets(.benchB, at: 120, [4, 4, 4, 4])) }
        #expect(bench.next == 110)
    }
}

@Suite struct TimeOff {
    @Test func threeWeeksIsNormalAndMoreIsLighter() {
        var bench = Weekly(.benchB, at: 120)
        bench.did(8, 7, 6, 6)
        bench.wait(14)
        #expect(bench.next == 120)
        bench.wait(1)
        #expect(bench.next == 110)
        #expect(bench.reason.contains("3 weeks"))
        bench.did(8, 8, 8, 8, left: 4)
        #expect(bench.next == 120)
        bench.did(8, 7, 6, 6)
        #expect(bench.next == 120)
        bench.did(8, 7, 6, 6)
        #expect(bench.next == 125)
    }

    @Test func eightWeeksMeansFindingTheWeightAgain() {
        var bench = Weekly(.benchB, at: 120)
        bench.did(8, 7, 6, 6)
        bench.wait(49)
        #expect(bench.next == 110)
        bench.wait(1)
        #expect(bench.plan.prescription?.target == .find(old: 120))
        bench.add(sets(.benchB, at: 80, [8], left: 4) + sets(.benchB, at: 100, [7, 6]))
        #expect(bench.next == 100)
    }

    @Test func eitherBenchDayCounts() {
        var bench = Weekly(.benchB, at: 120)
        bench.did(8, 7, 6, 6)
        bench.log.append(.workout(Workout(start + 20, .d, sets: sets(.benchD, at: 110, [8, 8, 8]))))
        #expect(bench.coach.plan(for: .benchB, on: start + 30).prescription?.weight == 120)
    }
}

@Suite struct FindingAWeight {
    @Test func usesTheHeaviestSetThatFits() {
        var curl = Weekly(.curl, at: nil)
        #expect(curl.plan.prescription?.target == .find(old: nil))
        curl.add(sets(.curl, at: 20, [12], left: 4) + sets(.curl, at: 30, [10], left: 1) + sets(.curl, at: 40, [6], left: 0))
        #expect(curl.next == 30)
    }

    @Test func countsEverySetHoweverManyItTakes() {
        var curl = Weekly(.curl, at: nil)
        curl.add(sets(.curl, at: 10, [12], left: 4) + sets(.curl, at: 15, [12], left: 4) + sets(.curl, at: 20, [12], left: 4)
            + sets(.curl, at: 25, [10], left: 3) + sets(.curl, at: 30, [9], left: 1))
        #expect(curl.next == 30)
    }

    @Test func findingIsTheSameWhenChangesAreMarked() {
        var curl = Weekly(.curl, at: nil)
        curl.add([10, 15, 20, 25, 30].flatMap { sets(.curl, at: $0, [$0 == 30 ? 9 : 12], left: $0 == 30 ? 1 : 4) },
                 change: .fromNowOn)
        #expect(curl.next == 30)
    }

    @Test func aWeightChosenInABonusSetSticks() {
        var raises = Weekly(.lateralRaise, at: 100)
        raises.add(sets(.lateralRaise, at: 100, [10, 10, 10]) + sets(.lateralRaise, at: 90, [12]), change: .fromNowOn)
        #expect(raises.next == 90)
    }

    @Test func repsAboveTheRangeDoNotFit() {
        var curl = Weekly(.curl, at: nil)
        curl.add(sets(.curl, at: 10, [25, 25], left: 4))
        #expect(curl.next == nil)
    }

    @Test func bodyweightTooHardWhileFinding() {
        var chins = Weekly(.chinUp, at: nil)
        for _ in 1...2 { chins.add(sets(.chinUp, at: 0, [5, 4, 4], left: 1)) }
        #expect(chins.plan.prescription?.exercise == .pulldown)
    }

    @Test func keepsLookingWhenNothingFits() {
        var curl = Weekly(.curl, at: nil)
        curl.add(sets(.curl, at: 50, [5, 4], left: 0))
        #expect(curl.plan.prescription?.target == .find(old: nil))
        #expect(curl.reason.contains("No set showed"))
    }
}

@Suite struct ByHand {
    @Test func todayOnlyReturnsToTheSavedWeight() {
        var bench = Weekly(.benchB, at: 120)
        bench.did(8, 7, 6, 6)
        bench.add(sets(.benchB, at: 100, [8, 8, 8, 8]), change: .todayOnly)
        #expect(bench.next == 120)
        bench.did(8, 7, 6, 6)
        #expect(bench.next == 120)  // the count restarted
    }

    @Test func fromNowOnSticks() {
        var bench = Weekly(.benchB, at: 120)
        bench.add(sets(.benchB, at: 120, [4]) + sets(.benchB, at: 105, [8, 7, 6]), change: .fromNowOn)
        #expect(bench.next == 105)
    }

    /// Picked during a workout or outside one, a heavier weight counts as going up.
    @Test(arguments: [true, false])
    func aHeavierWeightPickedByHandIsGoingUp(duringWorkout: Bool) {
        func pick(_ weight: Double, then reps: [Int]) -> Weekly {
            var row = Weekly(.row, at: 100)
            row.did(10, 10, 10)
            if !duringWorkout { row.log.append(.weightSet(row.day, .row, .row, weight)) }
            row.add(sets(.row, at: weight, reps), change: duringWorkout ? .fromNowOn : nil)
            return row
        }
        #expect(pick(105, then: [6, 6, 6]).next == 100)  // too heavy the first time
        #expect(pick(120, then: [5, 5, 5]).next == 100)
        var big = pick(120, then: [6, 6, 6])  // a big step, so 2 below the range is allowed
        #expect(big.next == 120)
        for _ in 1...3 { big.did(6, 6, 6) }
        #expect(big.next == 120)
        for _ in 1...2 { big.did(6, 6, 6) }
        #expect(big.next! < 120)  // four workouts are over
    }

    @Test func goingUpByHandReturnsToTheLastWeightLifted() {
        var row = Weekly(.row, at: 100)
        for _ in 1...2 { row.did(12, 10, 10) }
        #expect(row.next == 105)
        row.log.append(.weightSet(row.day, .row, .row, 110))  // 105 was never lifted
        row.did(4, 4, 4)
        #expect(row.next == 100)
    }

    @Test func setOutsideAWorkout() {
        var bench = Weekly(.benchB, at: 120)
        bench.did(8, 7, 6, 6)
        bench.wait(60)
        bench.log.append(.weightSet(bench.day, .benchB, .bench, 95))
        #expect(bench.next == 95)
    }

    @Test func correctingAnOldSetCorrectsWhatFollows() {
        var bench = Weekly(.benchB, at: 120)
        for _ in 1...2 { bench.did(8, 7, 6, 6) }
        #expect(bench.next == 125)
        bench.log[0] = .workout(Workout(start, .b, sets: sets(.benchB, at: 120, [6, 6, 6, 6])))
        #expect(bench.next == 120)
    }

    @Test func aCorrectedWeightThatIsABigStepNeedsTheStricterTest() {
        var row = Weekly(.row, at: 100)
        for _ in 1...2 { row.did(12, 10, 10) }
        #expect(row.next == 105)
        row.log.append(.weightCorrected(row.day, .row, guess: 105, real: 115))
        #expect(row.next == 100)
        #expect(row.reason.contains("big one"))
        for _ in 1...2 { row.did(12, 11, 11) }
        #expect(row.next == 115)
    }

    @Test func aStartingWeightThatDoesNotExist() {
        var row = Weekly(.row, at: 100)
        row.log.append(.weightCorrected(row.day, .row, guess: 100, real: 110))
        #expect(row.next == 110)
    }

    @Test func todayOnlyAfterALongBreakStillNeedsFinding() {
        var bench = Weekly(.benchB, at: 120)
        bench.did(8, 7, 6, 6)
        bench.wait(60)
        bench.add(sets(.benchB, at: 80, [8, 8, 8, 8]), change: .todayOnly)
        #expect(bench.plan.prescription?.target == .find(old: nil))
    }

    @Test func fromNowOnSticksAfterTimeOffAndPain() {
        for days in [25, 60] {
            var bench = Weekly(.benchB, at: 120)
            bench.did(6, 6, 6, 6)
            bench.wait(days)
            bench.add(sets(.benchB, at: 100, [5, 5, 5, 4]), change: .fromNowOn)
            #expect(bench.next == 100)
        }
        for used in [85.0, 110] {
            var row = Weekly(.row, at: 100)
            row.hurt(.elsewhere, .weight(90), reps: 10)
            row.add(sets(.row, at: used, [10, 10, 10]), change: .fromNowOn)
            #expect(row.next == used)
        }
    }

    @Test func asksForTheNextWeightWhenReadyToGoUp() {
        var row = Weekly(.row, at: 100)
        row.did(12, 10, 10)
        #expect(row.plan.prescription?.nextWeightQuestion == nil)
        row.did(12, 10, 10)
        #expect(row.plan.prescription?.nextWeightQuestion == .init(above: 100, guess: 105))
        #expect(row.next == 105)  // stands if there is no answer
        row.log.append(.weightCorrected(row.day, .row, guess: 105, real: 105))
        #expect(row.plan.prescription?.nextWeightQuestion == nil)
        #expect(row.next == 105)
    }

    @Test func stopsAskingOnceTheQuestionIsOld() {
        var row = Weekly(.row, at: 100)
        for _ in 1...2 { row.did(12, 10, 10) }
        #expect(row.coach.plan(for: .row, on: row.day + 60).prescription?.nextWeightQuestion == nil)
        row.log.append(.weightSet(row.day, .row, .row, 60))
        #expect(row.plan.prescription?.nextWeightQuestion == nil)
    }

    @Test func asksEvenWhenTheGuessIsABigStep() {
        var row = Weekly(.row, at: 60)
        for _ in 1...2 { row.did(12, 10, 10) }
        #expect(row.next == 60)
        #expect(row.plan.prescription?.nextWeightQuestion == .init(above: 60, guess: 65))
        row.log.append(.weightCorrected(row.day, .row, guess: 65, real: 62.5))
        #expect(row.next == 62.5)
    }

    @Test func asksDuringTheWorkoutAndKeepsTheAnswer() {
        var row = Weekly(.row, at: 100)
        row.did(12, 10, 10)
        let before = row.log
        let today = row.day
        var workout = Workout(today, .b, sets: sets(.row, at: 100, [12, 10, 10]))
        row.log = before + [.workout(workout)]
        #expect(row.coach.plan(for: .row, on: today).prescription?.nextWeightQuestion == .init(above: 100, guess: 105))
        let answer = LogEntry.weightCorrected(today, .row, guess: 105, real: 104)

        // Later in the same workout, a set is fixed. The machine's weight is still remembered.
        workout.sets[0].reps = 9
        workout.sets += sets(.benchB, at: 120, [8])
        row.log = before + [.workout(workout), answer]
        #expect(row.next == 100)
        row.day = today + 7
        for _ in 1...2 { row.did(12, 10, 10) }
        #expect(row.next == 104)
    }

    @Test func neverAsksAboutBarbellsChinUpsOrKnownWeights() {
        for (slot, reps) in [(Slot.benchB, [8, 7, 6, 6]), (.chinUp, [10, 8, 8])] {
            var weekly = Weekly(slot, at: 120)
            for _ in 1...2 { weekly.add(sets(slot, at: 120, reps)) }
            #expect(weekly.next! > 120)
            #expect(weekly.plan.prescription?.nextWeightQuestion == nil)
        }
        var row = Weekly(.row, at: 100, settings: Settings(weights: [.row: Weights([100, 104])]))
        for _ in 1...2 { row.did(12, 10, 10) }
        #expect(row.next == 104)
        #expect(row.plan.prescription?.nextWeightQuestion == nil)
    }

    @Test func aCorrectedWeightThatIsStillSmallIsUsedAtOnce() {
        var row = Weekly(.row, at: 100)
        for _ in 1...2 { row.did(12, 10, 10) }
        row.log.append(.weightCorrected(row.day, .row, guess: 105, real: 102.5))
        #expect(row.next == 102.5)
    }

    @Test func liftedWeightsAreRealExceptForTodayOnly() {
        var row = Weekly(.row, at: 100)
        row.add(sets(.row, at: 103, [12, 12, 12]), change: .todayOnly)
        for _ in 1...2 { row.did(12, 10, 10) }
        #expect(row.next == 105)
        row.add(sets(.row, at: 107, [12, 10, 10]), change: .fromNowOn)
        row.add(sets(.row, at: 104, [5, 5, 5]), change: .fromNowOn)
        for _ in 1...2 { row.did(12, 10, 10) }
        #expect(row.next == 105)
        for _ in 1...2 { row.did(12, 10, 10) }
        #expect(row.next == 107)
    }
}

@Suite struct Starts {
    @Test func hipExtensionsStartSlowly() {
        var hips = Weekly(.hipExtension, at: nil)
        for _ in 1...3 {
            #expect(hips.next == 0)
            hips.did(12, 12, 12, left: 4)
        }
        #expect(hips.next == 10)
        hips.did(12, 12, 12, left: 4)
        #expect(hips.next == 20)
        hips.did(12, 10, 10, left: [4, 4, 3])  // normal rules from here, and this one is good
        #expect(hips.next == 20)
        hips.did(12, 10, 10)
        #expect(hips.next == 30)
        hips.did(12, 12, 12, left: 4)  // never far too easy
        #expect(hips.next == 30)
    }

    @Test func hipExtensionsStartSlowlyAgainAfterEightWeeks() {
        var hips = Weekly(.hipExtension, at: nil)
        for _ in 1...5 { hips.did(12, 12, 12, left: 4) }
        #expect(hips.next == 30)
        hips.wait(50)
        for _ in 1...3 {
            #expect(hips.next == 0)
            hips.did(12, 12, 12, left: 4)
        }
        #expect(hips.next == 10)
    }

    @Test func gentleStart() {
        let gentle = Settings(gentleStarts: [.row: .init(workouts: 4, sets: 2, repsLeft: 2)])
        var row = Weekly(.row, at: 100, settings: gentle)
        #expect(row.plan.prescription?.sets == 2)
        #expect(row.plan.prescription?.repsLeft == 2)
        row.did(12, 12, left: 4)
        #expect(row.next == 100)  // never far too easy
        row.did(12, 9, left: [2, 1])
        #expect(row.next == 105)
        for _ in 1...2 { row.did(8, 8, left: 2) }
        #expect(row.plan.prescription?.sets == 3)
        #expect(row.plan.prescription?.repsLeft == 1)
    }
}

@Suite struct OneSetGentleStart {
    @Test func oneSetIsEnough() {
        let gentle = Settings(gentleStarts: [.row: .init(workouts: 2, sets: 1, repsLeft: 2)])
        var row = Weekly(.row, at: 100, settings: gentle)
        for _ in 1...2 { row.did(12, left: 2) }
        #expect(row.next == 105)
    }
}

@Suite struct SeveralSlipping {
    func log(_ weeks: [[Int]], withCurls: Bool = true) -> [LogEntry] {
        weeks.enumerated().map { week, reps in
            .workout(Workout(start + week * 7, .b, sets:
                sets(.benchB, at: 120, reps.map { $0 - 5 }) + sets(.row, at: 100, reps) + sets(.triceps, at: 60, reps)
                + (withCurls ? sets(.curl, at: 40, reps) : [])))
        }
    }

    func coach(_ log: [LogEntry]) -> Coach {
        Coach(settings: Settings(startingWeights: [
            .init(.benchB, .bench): 120, .init(.row, .row): 100, .init(.triceps, .triceps): 60,
            .init(.curl, .curl): 40,
            .init(.squat, .squat): 200,
        ]), log: log)
    }

    let slipping = [[11, 11, 11], [10, 10, 10], [9, 9, 9]]

    @Test func fourExercisesLosingRepsTwice() {
        #expect(coach(log(slipping, withCurls: false)).plan(on: start + 21).slipping.isEmpty)
        #expect(coach(log(Array(slipping.prefix(2)))).plan(on: start + 21).slipping.isEmpty)
        #expect(coach(log(slipping)).plan(on: start + 21).slipping == [.bench, .row, .triceps, .curl])
        #expect(coach(log([[11, 11, 11], [10, 10, 10], [10, 10, 10]])).plan(on: start + 21).slipping.isEmpty)
    }

    @Test func stillSlippingAfterTheWeightsComeDown() {
        #expect(coach(log([[6, 6, 6], [5, 5, 5], [4, 4, 4]].map { $0.map { $0 + 5 } })).plan(on: start + 21).slipping.count == 4)
        let heavy = [[8, 8, 8], [7, 7, 7], [6, 6, 6]]
        let entries = heavy.enumerated().map { week, reps in
            LogEntry.workout(Workout(start + week * 7, .b, sets:
                sets(.benchB, at: 120, reps.map { $0 - 3 }) + sets(.row, at: 100, reps) + sets(.triceps, at: 60, reps)
                + sets(.curl, at: 40, reps)))
        }
        #expect(coach(entries).plan(for: .row, on: start + 21).prescription?.weight == 95)
        #expect(coach(entries).plan(on: start + 21).slipping == [.bench, .row, .triceps, .curl])
    }

    @Test func oldLossesExpire() {
        #expect(!coach(log(slipping)).plan(on: start + 35).slipping.isEmpty)
        #expect(coach(log(slipping)).plan(on: start + 36).slipping.isEmpty)
    }

    @Test func skippingFourthSetsForTwoWeeks() {
        let yes = coach(log(slipping) + [.fourthSetsAnswer(start + 15, skip: true)])
        #expect(yes.plan(on: start + 21).slipping.isEmpty)
        #expect(yes.plan(for: .squat, on: start + 28).prescription?.sets == 3)
        #expect(yes.plan(for: .benchB, on: start + 28).prescription?.sets == 3)
        #expect(yes.plan(for: .squat, on: start + 29).prescription?.sets == 4)
        let no = coach(log(slipping) + [.fourthSetsAnswer(start + 15, skip: false)])
        #expect(no.plan(on: start + 21).slipping.isEmpty)
        #expect(no.plan(for: .squat, on: start + 21).prescription?.sets == 4)
    }
}
