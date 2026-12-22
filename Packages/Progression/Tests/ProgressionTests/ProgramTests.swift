import Testing
@testable import Progression

@Suite struct ProgramData {
    @Test func appName() { #expect(Progression.appName == "Lifting") }

    @Test func theWeekHas41SetsAnd4BonusSets() {
        #expect(Program.slots.filter { !$0.isBonus }.map(\.sets).reduce(0, +) == 41)
        #expect(Program.slots.map { $0.isBonus ? $0.sets : $0.bonusSets }.reduce(0, +) == 4)
        #expect(Letter.allCases.map { Program.slots(on: $0).count } == [3, 4, 4, 3])
    }

    /// Written out again from PROGRAM.md, so a slip in either copy shows.
    @Test func theTable() {
        let table = Program.slots.map {
            "\($0.letter.rawValue) \($0.slot) \($0.sets)x\($0.reps.lowerBound)-\($0.reps.upperBound) left \($0.repsLeft)"
                + " rest \($0.rest) or \($0.replacement.map { "\($0)" } ?? "skip")"
        }
        #expect(table == [
            "A squat 4x5-8 left 2 rest 150 or beltSquat",
            "A legCurl 3x8-12 left 1 rest 90 or lyingLegCurl",
            "A facePull 3x10-15 left 1 rest 90 or rearDelt",
            "B benchB 4x5-8 left 2 rest 150 or chestPress",
            "B row 3x8-12 left 1 rest 120 or otherRow",
            "B triceps 3x8-15 left 1 rest 60 or pushdown",
            "B curl 3x8-12 left 1 rest 60 or skip",
            "C legExtension 3x10-15 left 1 rest 90 or beltSquat",
            "C hipExtension 3x8-12 left 2 rest 120 or hipThrust",
            "C crunch 3x10-15 left 1 rest 90 or skip",
            "C calfRaise 3x8-12 left 1 rest 90 or skip",
            "D benchD 3x6-10 left 2 rest 150 or chestPress",
            "D chinUp 3x6-10 left 2 rest 120 or pulldown",
            "D lateralRaise 3x8-12 left 1 rest 90 or dumbbellRaise",
        ])
        #expect(Program.slots.filter { $0.replacementReps != nil }.map(\.slot) == [.squat, .legExtension])
        #expect(Program.slots.allSatisfy { $0.replacementReps ?? 8...12 == 8...12 })
    }

    @Test func whatToCut() {
        #expect(Program.cuts(on: .a) == [.lastSet(.squat), .lastSet(.facePull)])
        #expect(Program.cuts(on: .b) == [.exercise(.curl), .lastSet(.benchB)])
        #expect(Program.cuts(on: .c) == [.exercise(.calfRaise), .lastSet(.crunch)])
        #expect(Program.cuts(on: .d) == [.lastSet(.lateralRaise), .lastSet(.benchD)])
    }

    @Test func workoutsFollowInOrder() {
        #expect(Coach(settings: Settings(), log: []).nextLetter == .a)
        let log = [Letter.a, .b, .c, .d].enumerated().map { LogEntry.workout(Workout(start + $0, $1, sets: [])) }
        #expect((1...4).map { Coach(settings: Settings(), log: Array(log.prefix($0))).nextLetter } == [.b, .c, .d, .a])
    }

    @Test func fixedOrders() {
        #expect(Program.orderBroken(byStarting: .legCurl, unfinished: [.squat]) != nil)
        #expect(Program.orderBroken(byStarting: .legCurl, unfinished: [.facePull]) == nil)
        #expect(Program.orderBroken(byStarting: .facePull, unfinished: [.squat]) == nil)
        #expect(Program.orderBroken(byStarting: .hipExtension, unfinished: [.legExtension, .crunch]) == nil)
        #expect(Program.orderBroken(byStarting: .triceps, unfinished: [.benchB]) != nil)
        #expect(Program.orderBroken(byStarting: .curl, unfinished: [.row]) != nil)
        #expect(Program.orderBroken(byStarting: .crunch, unfinished: [.hipExtension]) != nil)
    }

    @Test func warmUps() {
        func warmUps(_ exercise: Exercise, _ weight: Double) -> [[Double]] {
            Program.warmUps(for: exercise, at: weight, using: exercise.usualWeights).map { [$0.weight, Double($0.reps)] }
        }
        for exercise in [Exercise.squat, .bench] {
            // Fewest plates within 5% of the working weight: 95 is one pair of 25s, where 100 takes two pairs.
            #expect(warmUps(exercise, 125) == [[45, 5], [75, 5], [95, 3]])
            #expect(warmUps(exercise, 225) == [[45, 5], [135, 5], [185, 3]])
            #expect(warmUps(exercise, 245) == [[45, 5], [135, 5], [185, 3]])
            #expect(warmUps(exercise, 100) == [[45, 5], [55, 5], [75, 3]])  // ties go to the lighter
            #expect(warmUps(exercise, 75) == [[45, 5], [60, 3]])  // 60% would be the bar again
            #expect(warmUps(exercise, 45) == [[45, 5]])
        }
        #expect(warmUps(.chinUp, 20) == [[0, 5]])
        #expect(warmUps(.hipExtension, 0) == [])
        #expect(warmUps(.hipExtension, 10) == [[0, 5]])
        #expect(warmUps(.legCurl, 100) == [])
    }

    @Test func rowsWarmUpOnlyWhenTheyComeFirst() {
        let settings = Settings(startingWeights: [.init(.row, .row): 90, .init(.row, .otherRow): 70,
                                                   .init(.benchB, .bench): 125],
                                weights: [.row: Weights([30, 48, 60, 90])])
        let plan = Coach(settings: settings, log: []).plan(on: start, letter: .b)
        func warmUps(_ slot: Slot) -> [Program.WarmUp] { plan.slots.first { $0.slot == slot }!.prescription!.warmUps }
        #expect(warmUps(.row) == [Program.WarmUp(weight: 48, reps: 5, onlyIfFirst: true)])
        #expect(plan.slots[1].replacement?.warmUps == [Program.WarmUp(weight: 40, reps: 5, onlyIfFirst: true)])
        #expect(warmUps(.benchB).allSatisfy { !$0.onlyIfFirst })
    }

    @Test func calendarDays() {
        #expect(CalendarDay(1970, 1, 1).number == 0)
        #expect(CalendarDay(2028, 3, 1) - CalendarDay(2028, 2, 28) == 2)
        #expect(CalendarDay(2031, 1, 1) - CalendarDay(2030, 1, 1) == 365)
        #expect((CalendarDay(2030, 12, 31) + 1).description == "2031-01-01")
    }
}
