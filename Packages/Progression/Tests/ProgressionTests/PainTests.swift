import Testing
@testable import Progression

@Suite struct GeneralPain {
    @Test func aLighterWeightThatHurtTooIsTheOneToGoBelow() {
        var row = Weekly(.row, at: 200)
        row.add(sets(.row, at: 200, [12]) + sets(.row, at: 160, [12]),
                pains: [Pain(.row, .row, .elsewhere, hurtAt: 160)])
        #expect(row.next == 150)
    }

    @Test func startsAtTheWeightThatDidNotHurtAndClimbsBack() {
        var row = Weekly(.row, at: 100)
        row.hurt(.elsewhere, .weight(90), reps: 10)
        #expect(row.next == 90)
        row.did(8, 8)  // any pain-free workout is enough
        #expect(row.next == 95)
        row.did(8, 8, 8)
        #expect(row.next == 100)
        #expect(row.reason.contains("Normal rules"))
        row.did(12, 10, 10)
        #expect(row.next == 100)
        row.did(12, 10, 10)
        #expect(row.next == 105)
    }

    @Test func noPainFreeWeightMeansTheReplacementThenHalf() {
        var row = Weekly(.row, at: 100)
        row.settings.startingWeights[.init(.row, .otherRow)] = 80
        row.hurt(.elsewhere, .none, reps: 10)
        #expect(row.plan.prescription?.exercise == .otherRow)
        #expect(row.next == 80)
        row.did(10, 10, 10)
        #expect(row.plan.prescription?.exercise == .otherRow)
        row.did(10, 10, 10)
        #expect(row.plan.prescription?.exercise == .row)
        #expect(row.next == 50)
        // About 10% at a time until within 10% of the old weight, then one step.
        var weights: [Double] = []
        for _ in 1...8 {
            row.did(10, 10, 10)
            weights.append(row.next!)
        }
        #expect(weights == [55, 60, 65, 70, 75, 80, 90, 95])
    }

    @Test func climbingFromHalfTakesBiggerStepsWhenHeavier() {
        var bench = Weekly(.benchB, at: 200)
        bench.settings.startingWeights[.init(.benchB, .chestPress)] = 100
        bench.hurt(.elsewhere, .none, reps: 6)
        for _ in 1...2 { bench.did(6, 6, 6, 6) }
        var weights = [bench.next!]
        while weights.last! < 200 {
            bench.did(6, 6, 6, 6)
            weights.append(bench.next!)
        }
        #expect(weights == [100, 110, 120, 130, 145, 160, 175, 190, 195, 200])
    }

    @Test func climbingFromALowPainFreeWeightIsJustAsFast() {
        var bench = Weekly(.benchB, at: 200)
        bench.hurt(.elsewhere, .weight(120), reps: 6)
        var weights = [bench.next!]
        while weights.last! < 200 {
            bench.did(6, 6, 6, 6)
            weights.append(bench.next!)
        }
        #expect(weights == [120, 130, 145, 160, 175, 190, 195, 200])
    }

    /// The person lifting often knows best on the way back.
    @Test func weightsPickedByHandOnTheWayBackStick() {
        var bench = Weekly(.benchB, at: 200)
        bench.hurt(.elsewhere, .weight(120), reps: 6)
        bench.add(sets(.benchB, at: 160, [6, 6, 6, 6]), change: .fromNowOn)
        #expect(bench.next == 160)
        bench.did(6, 6, 6, 6)
        #expect(bench.next == 175)
        bench.add(sets(.benchB, at: 130, [6, 6, 6, 6]), change: .fromNowOn)
        #expect(bench.next == 130)
        bench.log.append(.weightSet(bench.day, .benchB, .bench, 200))
        #expect(bench.next == 200)
        bench.did(8, 7, 6, 6)
        #expect(bench.reason.contains("One more like it"))
    }

    @Test func saysWhenAnExerciseIsComingBackFromPain() {
        func isBack(_ weekly: Weekly) -> Bool { weekly.plan.prescription!.isComingBackFromPain }

        var row = Weekly(.row, at: 100)
        #expect(!isBack(row))
        row.hurt(.elsewhere, .weight(95), reps: 10)
        #expect(isBack(row))
        row.did(10, 10, 10)
        #expect(row.next == 100)
        #expect(!isBack(row))

        // Time off and a first slow start aren't pain.
        row.wait(20)
        #expect(row.next == 90)
        #expect(!isBack(row))
        var hips = Weekly(.hipExtension, at: nil)
        #expect(!isBack(hips))
        hips.did(12, 12, 12, left: 4)
        hips.wait(60)
        #expect(hips.next == 0)
        #expect(!isBack(hips))
    }

    @Test func bothBenchDaysAreOneExerciseForPain() {
        let settings = Settings(startingWeights: [
            .init(.benchB, .bench): 120, .init(.benchD, .bench): 110,
            .init(.benchB, .chestPress): 90, .init(.benchD, .chestPress): 80,
        ])
        func after(_ painFree: Pain.PainFree, _ more: LogEntry...) -> SlotPlan {
            let hurt = LogEntry.workout(Workout(start, .b, sets: sets(.benchB, at: 120, [6]),
                                                pains: [Pain(.benchB, .bench, .elsewhere, painFree: painFree)]))
            return Coach(settings: settings, log: [hurt] + more).plan(for: .benchD, on: start + 10)
        }
        #expect(after(.weight(100)).prescription?.weight == 100)
        #expect(after(.weight(115)).prescription?.weight == 110)
        #expect(after(.notTried).prescription?.weight == 110)
        #expect(after(.none).prescription?.exercise == .chestPress)

        // Two pain-free workouts on the replacement, on either day, bring both back.
        let onD = LogEntry.workout(Workout(start + 3, .d, sets: sets(.benchD, .chestPress, at: 80, [8, 8, 8])))
        let onB = LogEntry.workout(Workout(start + 7, .b, sets: sets(.benchB, .chestPress, at: 90, [8, 8, 8, 8])))
        #expect(after(.none, onD).prescription?.exercise == .chestPress)
        #expect(after(.none, onD, onB).prescription?.exercise == .bench)
        #expect(after(.none, onD, onB).prescription?.weight == 55)
    }

    @Test func painWithTheReplacementRestartsTheWait() {
        var row = Weekly(.row, at: 100)
        row.settings.startingWeights[.init(.row, .otherRow)] = 80
        row.hurt(.elsewhere, .none, reps: 10)
        row.did(10, 10, 10)
        row.hurt(.elsewhere, .weight(70), reps: 10)
        #expect(row.next == 70)
        row.did(10, 10, 10)
        #expect(row.plan.prescription?.exercise == .otherRow)
        row.did(10, 10, 10)
        #expect(row.plan.prescription?.exercise == .row)
    }

    @Test func withoutAReplacementItIsSkippedForTwoTurns() {
        var crunch = Weekly(.crunch, at: 100)
        crunch.hurt(.elsewhere, .none, reps: 10)
        #expect(crunch.plan.prescription == nil)
        crunch.add([])
        #expect(crunch.plan.prescription == nil)
        crunch.add([])
        #expect(crunch.next == 50)
    }

    @Test func notTriedMeansAtLeastFivePercentLighter() {
        var row = Weekly(.row, at: 100)
        row.hurt(.elsewhere, .notTried, reps: 10, 10)
        #expect(row.next == 95)
    }

    @Test func painInAWarmUpCounts() {
        var bench = Weekly(.benchB, at: 120)
        bench.hurt(.elsewhere, .weight(100))
        #expect(bench.next == 100)
    }

    @Test func aRaiseThatWasNeverLiftedIsNotTheOldWeight() {
        var row = Weekly(.row, at: 100)
        for _ in 1...2 { row.did(12, 10, 10) }
        #expect(row.next == 105)
        row.hurt(.elsewhere, .weight(95))  // during a warm-up
        row.did(10, 10, 10)
        #expect(row.next == 100)
        #expect(row.reason.contains("Normal rules"))
    }

    @Test func aBigStepBackUpAllowsFewerReps() {
        var row = Weekly(.row, at: 70, settings: Settings(weights: [.row: Weights([60, 70])]))
        row.hurt(.elsewhere, .weight(60), reps: 10)
        row.did(10, 10, 10)
        #expect(row.next == 70)
        row.did(7, 7, 7)
        #expect(row.next == 70)
    }

    @Test func painAtTheLightestWeightMeansTheReplacement() {
        var chins = Weekly(.chinUp, at: 0)
        chins.hurt(.elsewhere, .notTried, reps: 8)
        #expect(chins.plan.prescription?.exercise == .pulldown)
    }

    @Test func painInAWarmUpAfterTimeOff() {
        var bench = Weekly(.benchB, at: 200)
        bench.did(6, 6, 6, 6)
        bench.wait(20)
        #expect(bench.next == 180)
        bench.hurt(.elsewhere, .notTried)
        #expect(bench.next == 170)
    }

    @Test func painInAWarmUpAfterALongBreakStillMeansFindingTheWeight() {
        var bench = Weekly(.benchB, at: 200)
        bench.did(6, 6, 6, 6)
        bench.wait(400)
        bench.hurtInWarmUp()
        #expect(bench.plan.prescription?.target == .find(old: nil))
    }

    @Test func dropsEvenWithoutAWeight() {
        var crunch = Weekly(.crunch, at: nil, settings: Settings(repeatedPain: [.crunch: .drop]))
        for _ in 1...2 { crunch.hurtInWarmUp() }
        #expect(crunch.plan.prescription == nil)
    }

    @Test func aCorrectedWeightIsNotTheWayBack() {
        var row = Weekly(.row, at: 105)
        row.hurtInWarmUp()
        #expect(row.next == 95)
        row.log.append(.weightCorrected(row.day, .row, guess: 105, real: 110))
        for _ in 1...2 { row.did(10, 10, 10) }
        #expect(row.next == 110)
    }

    @Test func aLighterWeightChosenByHandIsALimit() {
        var bench = Weekly(.benchB, at: 120)
        bench.add(sets(.benchB, at: 120, [6]) + sets(.benchB, at: 100, [6, 6]),
                  pains: [Pain(.benchB, .bench, .elsewhere)], change: .fromNowOn)
        #expect(bench.next == 100)
    }

    @Test func tricepsRestLongerWithoutCurls() {
        var curl = Weekly(.curl, at: 40)
        #expect(curl.coach.plan(for: .triceps, on: start).prescription?.rest == 60)
        curl.hurt(.elsewhere, .none, reps: 10)
        #expect(curl.coach.plan(for: .triceps, on: curl.day).prescription?.rest == 90)
    }

    @Test func painRestartsTheCountAndIsNeverTooHeavy() {
        var row = Weekly(.row, at: 100)
        row.did(12, 10, 10)
        row.hurt(.elsewhere, .weight(98), reps: 12, 10, 10)
        #expect(row.next == 98)
        row.did(12, 10, 10)
        #expect(row.next == 100)
        row.did(12, 10, 10)
        #expect(row.next == 100)

        var heavy = Weekly(.row, at: 100)
        heavy.did(5, 5, 5)
        heavy.hurt(.elsewhere, .weight(98), reps: 5, 5, 5)
        #expect(heavy.next == 98)  // too heavy twice would give 95
    }

    @Test func aShorterRangeAtTheSameWeightIsNotPainFree() {
        for weight in [100.0, 110] {
            var row = Weekly(.row, at: 100)
            row.hurt(.elsewhere, .weight(weight), reps: 10, 10)
            #expect(row.next == 95)
        }
        // Going lighter still counts, whatever the range.
        var lighter = Weekly(.row, at: 100)
        lighter.hurt(.elsewhere, .weight(85), reps: 10, 10)
        #expect(lighter.next == 85)
    }

    @Test func chinUpsRestartAtBodyweightAfterPain() {
        for painFree in [Pain.PainFree.notTried, .weight(20)] {
            var chins = Weekly(.chinUp, at: 40)
            chins.hurt(.elsewhere, painFree, reps: 8)
            #expect(chins.next == 0)
            chins.did(8, 8, 8)
            #expect(chins.next == 2.5)
        }
        var none = Weekly(.chinUp, at: 40)
        none.settings.startingWeights[.init(.chinUp, .pulldown)] = 80
        none.hurt(.elsewhere, .none, reps: 8)
        #expect(none.plan.prescription?.exercise == .pulldown)
        for _ in 1...2 { none.did(8, 8, 8) }
        #expect(none.plan.prescription?.exercise == .chinUp)
        #expect(none.next == 0)
    }

    @Test func painRulesOverrideTimeOff() {
        var row = Weekly(.row, at: 100)
        row.hurt(.elsewhere, .weight(90), reps: 10)
        row.wait(30)
        #expect(row.next == 90)
    }

    @Test func dropsAnExerciseThatHurtsAgain() {
        for second in [Pain.PainFree.notTried, .none] {
            var crunch = Weekly(.crunch, at: 100, settings: Settings(repeatedPain: [.crunch: .drop]))
            crunch.hurt(.elsewhere, .notTried, reps: 10)
            #expect(crunch.next == 95)
            crunch.did(10, 10, 10)
            crunch.hurt(.elsewhere, second, reps: 10)
            for _ in 1...3 { crunch.add([]) }
            #expect(crunch.plan.prescription == nil)
            #expect(crunch.plan.change!.contains("dropped"))
        }
    }

    @Test func restartsAtAChosenWeightWhenPainRepeats() {
        var pulls = Weekly(.facePull, at: 60, settings: Settings(repeatedPain: [.facePull: .restart(at: 35)]))
        pulls.settings.startingWeights[.init(.facePull, .rearDelt)] = 80
        pulls.hurt(.elsewhere, .weight(50), reps: 12)
        #expect(pulls.next == 35)
        pulls.hurt(.elsewhere, .notTried, reps: 12)
        #expect(pulls.plan.prescription?.exercise == .rearDelt)
        for _ in 1...2 { pulls.did(12, 12, 12) }
        #expect(pulls.plan.prescription?.exercise == .facePull)
        #expect(pulls.next == 35)
    }

    @Test func adviceDuringAWorkout() {
        #expect(Coach.advice(onPainIn: .squat, slot: .squat, place: .lowerBack).contains("belt squats"))
        #expect(Coach.advice(onPainIn: .row, slot: .row, place: .elsewhere).contains("another row"))
        #expect(Coach.advice(onPainIn: .curl, slot: .curl, place: .elsewhere).contains("stop this exercise"))
    }
}

@Suite struct BackPain {
    let settings = Settings(startingWeights: [
        .init(.squat, .squat): 200, .init(.squat, .beltSquat): 90, .init(.hipExtension, .hipThrust): 120,
        .init(.row, .row): 100, .init(.benchB, .bench): 120,
    ])

    func workout(_ offset: Int, _ letter: Letter, _ sets: [LoggedSet] = [], _ pains: [Pain] = [], back: Bool? = nil) -> LogEntry {
        .workout(Workout(start + offset, letter, sets: sets, pains: pains, backHurts: back))
    }

    var squats: [LoggedSet] { sets(.squat, at: 200, [6, 6, 6, 6]) }
    var hips: [LoggedSet] { sets(.hipExtension, at: 0, [10, 10, 10]) }

    func coach(_ log: LogEntry...) -> Coach { Coach(settings: settings, log: log) }

    @Test func duringSquatsOnly() {
        let coach = coach(workout(0, .a, sets(.squat, at: 200, [6]), [Pain(.squat, .squat, .lowerBack)]))
        #expect(coach.plan(on: start + 2).asksAboutBack)
        #expect(coach.plan(for: .squat, on: start + 7).prescription?.exercise == .beltSquat)
        #expect(coach.plan(for: .hipExtension, on: start + 2).prescription?.exercise == .hipThrust)
    }

    var hurtDuringSquats: LogEntry { workout(0, .a, sets(.squat, at: 200, [6]), [Pain(.squat, .squat, .lowerBack)]) }

    @Test func duringSquatsAndGoneAfterwards() {
        let coach = coach(hurtDuringSquats, workout(1, .b, back: false), workout(3, .c, back: false))
        #expect(!coach.plan(on: start + 4).asksAboutBack)
        #expect(coach.plan(for: .squat, on: start + 7).prescription?.weight == 150)
        #expect(coach.plan(for: .hipExtension, on: start + 10).prescription?.weight == 0)
    }

    @Test func duringSquatsAndStillThereAfterwards() {
        let stillSore = [workout(2, .b, back: true), .backPain(began: start), .backPain(began: start + 2)]
        for later in stillSore {
            let coach = Coach(settings: settings, log: [hurtDuringSquats, later, workout(4, .c, back: false), workout(6, .d, back: false)])
            #expect(coach.plan(for: .squat, on: start + 7).prescription?.exercise == .beltSquat)
            #expect(coach.plan(for: .squat, on: later.day + 28).prescription?.exercise == .squat)
            #expect(coach.plan(for: .squat, on: later.day + 27).prescription?.exercise == .beltSquat)
        }
        let tooLate = coach(hurtDuringSquats, workout(3, .b, back: true), workout(4, .c, back: false), workout(6, .d, back: false))
        #expect(tooLate.plan(for: .squat, on: start + 7).prescription?.exercise == .squat)
    }

    @Test func withinTwoDaysOfSquatting() {
        let coach = coach(workout(0, .a, squats), .backPain(began: start + 2))
        #expect(coach.plan(on: start + 3).asksAboutBack)
        let squat = coach.plan(for: .squat, on: start + 7)
        #expect(squat.prescription?.exercise == .beltSquat)
        #expect(squat.prescription?.reps == 8...12)
        #expect(squat.returns == start + 30)
        let hip = coach.plan(for: .hipExtension, on: start + 7)
        #expect(hip.prescription?.exercise == .hipThrust)
        #expect(hip.returns == nil)
    }

    @Test func laterThanTwoDaysIsNotBlamedOnSquats() {
        let coach = coach(workout(0, .a, squats), .backPain(began: start + 3))
        let squat = coach.plan(for: .squat, on: start + 7)
        #expect(squat.prescription?.exercise == .beltSquat)
        #expect(squat.returns == nil)
    }

    @Test func overAfterTwoCalmWorkoutsButFourWeeksStillApply() {
        let base = [workout(0, .a, squats), LogEntry.backPain(began: start + 1)]
        let one = Coach(settings: settings, log: base + [workout(2, .b, back: false), workout(4, .c)])
        #expect(one.plan(on: start + 6).asksAboutBack)
        let two = Coach(settings: settings, log: base + [workout(2, .b, back: false), workout(6, .d, back: false)])
        #expect(!two.plan(on: start + 7).asksAboutBack)
        #expect(two.plan(for: .squat, on: start + 28).prescription?.exercise == .beltSquat)
        #expect(two.plan(for: .squat, on: start + 29).prescription?.exercise == .squat)
        #expect(two.plan(for: .squat, on: start + 29).prescription?.weight == 150)
        #expect(two.plan(for: .hipExtension, on: start + 9).prescription?.weight == 0)
        let hurt = Coach(settings: settings, log: base + [
            workout(2, .b, back: false), workout(4, .c, back: true), workout(6, .d, back: false),
        ])
        #expect(hurt.plan(on: start + 7).asksAboutBack)
    }

    @Test func returningToSquats() {
        var log = [workout(0, .a, squats), .backPain(began: start + 1),
                   workout(2, .b, back: false), workout(4, .c, back: false)]
        var weights: [Double] = []
        for week in 5...13 {
            let weight = Coach(settings: settings, log: log).plan(for: .squat, on: start + week * 7).prescription!.weight!
            weights.append(weight)
            log.append(workout(week * 7, .a, sets(.squat, at: weight, [5, 5, 5, 5])))
        }
        // One step a week to 180, which is within 10% of 200. Then the normal rules hold it there.
        #expect(weights == [150, 155, 160, 165, 170, 175, 180, 180, 180])
    }

    @Test func afterHipExtensions() {
        let coach = coach(workout(0, .c, hips), .backPain(began: start + 1),
                          workout(3, .d, back: false), workout(5, .a, back: false))
        #expect(coach.plan(for: .squat, on: start + 7).prescription?.exercise == .squat)
        #expect(coach.plan(for: .hipExtension, on: start + 28).prescription?.exercise == .hipThrust)
        #expect(coach.plan(for: .hipExtension, on: start + 29).prescription?.exercise == .hipExtension)
        #expect(coach.plan(for: .hipExtension, on: start + 29).prescription?.weight == 0)
    }

    @Test func aReplacementThatHurtsIsSkipped() {
        let coach = coach(workout(0, .c, hips), .backPain(began: start + 1),
                          workout(7, .c, sets(.hipExtension, .hipThrust, at: 120, [10]), [Pain(.hipExtension, .hipThrust, .lowerBack)]))
        #expect(coach.plan(for: .hipExtension, on: start + 14).prescription == nil)
        #expect(coach.plan(for: .squat, on: start + 14).prescription?.exercise == .beltSquat)
    }

    @Test func painInAnotherExerciseSoonAfterSquats() {
        let coach = coach(workout(0, .a, squats), workout(1, .b, sets(.row, at: 100, [10]), [Pain(.row, .row, .lowerBack)]))
        #expect(coach.plan(for: .squat, on: start + 7).returns == start + 29)
    }

    @Test func twiceWithinSixMonthsReplacesForGood() {
        func log(secondAt day: Int) -> [LogEntry] {
            [workout(0, .a, squats), .backPain(began: start + 1), workout(2, .b, back: false), workout(4, .c, back: false),
             workout(day, .a, squats), .backPain(began: start + day + 1),
             workout(day + 2, .b, back: false), workout(day + 4, .c, back: false)]
        }
        let soon = Coach(settings: settings, log: log(secondAt: 100)).plan(for: .squat, on: start + 300)
        #expect(soon.prescription?.exercise == .beltSquat)
        #expect(soon.change!.contains("for good"))
        let later = Coach(settings: settings, log: log(secondAt: 200)).plan(for: .squat, on: start + 300)
        #expect(later.prescription?.exercise == .squat)
    }

    @Test func backPainAfterLighterSquatsStartsLighterStill() {
        let first = workout(0, .a, sets(.squat, at: 200, [5]), [Pain(.squat, .squat, .lowerBack)])
        let calm = [workout(2, .b, back: false), workout(4, .c, back: false)]
        let log = [first] + calm + [workout(7, .a, sets(.squat, at: 150, [8, 8, 8, 8])), .backPain(began: start + 8),
                                    workout(9, .b, back: false), workout(11, .c, back: false)]
        // 25% below the 150 that set it off, not below the old 200.
        #expect(coach(first, calm[0], calm[1]).plan(for: .squat, on: start + 7).prescription?.weight == 150)
        #expect(Coach(settings: settings, log: log).plan(for: .squat, on: start + 40).prescription?.weight == 110)
    }

    @Test func neverRaisesTheSquat() {
        // Already back at 100 after another pain, when the back hurts too.
        let earlier = workout(0, .a, sets(.squat, at: 200, [5]), [Pain(.squat, .squat, .elsewhere, painFree: .weight(100))])
        let during = coach(earlier, workout(7, .a, sets(.squat, at: 100, [5]), [Pain(.squat, .squat, .lowerBack)]),
                           workout(8, .b, back: false), workout(9, .c, back: false))
        #expect(during.plan(for: .squat, on: start + 14).prescription?.weight == 75)
        let after = coach(earlier, .backPain(began: start + 20), workout(21, .b, back: false), workout(23, .c, back: false))
        #expect(after.plan(for: .squat, on: start + 28).prescription?.weight == 100)

        let lighter = coach(workout(0, .a, squats, [Pain(.squat, .squat, .lowerBack, painFree: .weight(100))]),
                            workout(1, .b, back: false), workout(3, .c, back: false))
        #expect(lighter.plan(for: .squat, on: start + 7).prescription?.weight == 100)
        let none = coach(workout(0, .a, squats, [Pain(.squat, .squat, .lowerBack, painFree: .none)]))
        #expect(none.plan(for: .squat, on: start + 7).prescription?.exercise == .beltSquat)
    }

    @Test func theEmptyBarHurting() {
        let bar = Settings(startingWeights: [.init(.squat, .squat): 45])
        let coach = Coach(settings: bar, log: [workout(0, .a, sets(.squat, at: 45, [5]), [Pain(.squat, .squat, .lowerBack)])])
        #expect(coach.plan(for: .squat, on: start + 7).prescription?.exercise == .beltSquat)
    }

    @Test func duringHipExtensions() {
        let hurts = [Pain(.hipExtension, .hipExtension, .lowerBack)]
        let once = [workout(0, .c, hips, hurts), workout(2, .d, back: false), workout(4, .a, back: false)]
        let coach = Coach(settings: settings, log: once)
        #expect(coach.plan(for: .hipExtension, on: start + 27).prescription?.exercise == .hipThrust)
        #expect(coach.plan(for: .hipExtension, on: start + 28).prescription?.exercise == .hipExtension)
        let twice = Coach(settings: settings, log: once + [workout(28, .c, hips, hurts)])
        #expect(twice.plan(for: .hipExtension, on: start + 90).change!.contains("for good"))
    }

    @Test func oneWorkoutIsBlamedOnce() {
        let coach = coach(workout(0, .a, squats), .backPain(began: start), workout(1, .b, back: false),
                          workout(2, .c, back: false), .backPain(began: start + 2),
                          workout(3, .d, back: false), workout(4, .a, back: false))
        #expect(coach.plan(for: .squat, on: start + 30).prescription?.exercise == .squat)
    }

    @Test func beltSquatsThatHurtTheBackAreSkippedEverywhere() {
        let legExtensionHurts = workout(1, .c, sets(.legExtension, at: 80, [10]),
                                         [Pain(.legExtension, .legExtension, .elsewhere, painFree: .none)])
        let coach = coach(workout(0, .a, squats), legExtensionHurts, .backPain(began: start + 2),
                          workout(3, .b, back: false), workout(5, .d, back: false),
                          workout(7, .a, sets(.squat, .beltSquat, at: 90, [10]), [Pain(.squat, .beltSquat, .lowerBack)]))
        #expect(coach.plan(for: .squat, on: start + 9).prescription == nil)
        #expect(coach.plan(for: .legExtension, on: start + 9).prescription == nil)
    }

    @Test func hipExtensionsRestartWithThreeBodyweightWorkouts() {
        var log = [workout(0, .c, hips), .backPain(began: start + 1), workout(3, .d, back: false), workout(5, .a, back: false)]
        for week in [10, 11, 12] {
            let plan = Coach(settings: settings, log: log).plan(for: .hipExtension, on: start + week * 7).prescription
            #expect(plan?.weight == 0)
            #expect(plan?.reason.contains("week") == false)
            log.append(workout(week * 7, .c, hips))
        }
        #expect(Coach(settings: settings, log: log).plan(for: .hipExtension, on: start + 91).prescription?.weight == 10)
    }

    @Test func saysWhenSquatsAndHipExtensionsAreComingBack() {
        var log = [workout(0, .a, squats), .backPain(began: start + 1),
                   workout(2, .b, back: false), workout(4, .c, back: false)]
        func isBack(_ slot: Slot, _ day: Int) -> Bool {
            Coach(settings: settings, log: log).plan(for: slot, on: start + day).prescription!.isComingBackFromPain
        }
        #expect(!isBack(.squat, 7))  // belt squats, which didn't hurt
        #expect(isBack(.squat, 35))
        #expect(isBack(.hipExtension, 9))
        for week in 1...3 { log.append(workout(week * 7 + 2, .c, hips)) }
        #expect(isBack(.hipExtension, 30))  // still adding weight after each workout
        log.append(workout(30, .c, sets(.hipExtension, at: 10, [12, 10, 10])))
        #expect(!isBack(.hipExtension, 37))  // normal rules from here
    }

    @Test func hipThrustsFollowOrdinaryPainRulesOnceTheyAreForGood() {
        var log: [LogEntry] = []
        for day in [0, 40] {
            log += [workout(day, .c, hips), .backPain(began: start + day + 1),
                    workout(day + 3, .d, back: false), workout(day + 5, .a, back: false)]
        }
        log.append(workout(80, .c, sets(.hipExtension, .hipThrust, at: 120, [10]),
                           [Pain(.hipExtension, .hipThrust, .elsewhere, painFree: .weight(100))]))
        #expect(Coach(settings: settings, log: log).plan(for: .hipExtension, on: start + 87).prescription?.weight == 100)
    }
}
