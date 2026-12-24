import Foundation
import Testing
@testable import WorkoutCore

@MainActor @Suite struct OldWorkouts {
    func goodBench(_ gym: Gym, _ first: Int = 8) {
        gym.skipTo(.b)
        gym.workout { slot, number in slot == .benchB ? (number == 1 ? first : 7) : 9 }
        gym.days(7)
    }

    @Test func correctingTheLatestWorkoutChangesTheNextWeight() throws {
        let gym = try Gym()
        goodBench(gym)
        goodBench(gym)
        #expect(gym.phone.nextWeight(.benchB, .bench)?.weight == 190)
        let id = gym.phone.log.workouts[1].id
        #expect(gym.phone.correct(id, .benchB, 1, weight: 185, reps: 6, repsLeft: 2, note: " Slow "))
        #expect(gym.phone.nextWeight(.benchB, .bench)?.weight == 185)
        #expect(gym.phone.log[id]?[.benchB]?.sets[0].note == "Slow")
        #expect(gym.phone.log[id]?[.benchB]?.rulesUse == nil)
    }

    @Test func correctingAnOlderWorkoutLeavesNewerWeightsAlone() throws {
        let gym = try Gym()
        goodBench(gym)
        goodBench(gym)
        let id = gym.phone.log.workouts[0].id
        #expect(!gym.phone.correct(id, .benchB, 1, weight: 185, reps: 5, repsLeft: 0, note: ""))
        #expect(gym.phone.nextWeight(.benchB, .bench)?.weight == 190)
        // The correction itself is saved and shown.
        gym.restartPhone()
        #expect(gym.phone.log[id]?[.benchB]?.sets[0].reps == 5)
        #expect(gym.phone.nextWeight(.benchB, .bench)?.weight == 190)
        // A second one keeps the first original.
        gym.phone.correct(id, .benchB, 2, weight: 185, reps: 4, repsLeft: 0, note: "")
        #expect(gym.phone.log[id]?[.benchB]?.rulesUse?.sets[0].reps == 8)
        #expect(gym.phone.nextWeight(.benchB, .bench)?.weight == 190)
    }

    @Test func aWeightSetByHandSinceWins() throws {
        let gym = try Gym()
        goodBench(gym)
        gym.phone.setWeight(200, .benchB, .bench)
        gym.phone.correct(gym.phone.log.workouts[0].id, .benchB, 1, weight: 180, reps: 8, repsLeft: 2, note: "")
        #expect(gym.phone.nextWeight(.benchB, .bench)?.weight == 200)
    }

    @Test func painOnTheOtherBenchDaySinceWins() throws {
        let gym = try Gym()
        goodBench(gym)
        gym.skipTo(.d)
        gym.phone.start()
        gym.lift()
        gym.act(.phone, .hurt(.benchD, .bench, .elsewhere, .stopped, weight: 170))
        while gym.state.current != nil { gym.lift() }
        gym.phone.finish()
        let next = gym.phone.nextWeight(.benchB, .bench)?.weight
        #expect(next! < 185)
        gym.phone.correct(gym.phone.log.workouts[0].id, .benchB, 1, weight: 205, reps: 8, repsLeft: 4, note: "")
        #expect(gym.phone.nextWeight(.benchB, .bench)?.weight == next)
    }

    @Test func backPainSinceWins() throws {
        let gym = try Gym()
        gym.workout()
        gym.days(1)
        gym.phone.reportBackPain(daysAgo: 0)
        let before = gym.phone.log.coach
        gym.phone.correct(gym.phone.log.workouts[0].id, .squat, 1, weight: 275, reps: 8, repsLeft: 2, note: "")
        gym.days(60)
        #expect(gym.phone.log.coach.plan(for: .squat, on: gym.phone.today) == before.plan(for: .squat, on: gym.phone.today))
    }

    @Test func anEditDuringAWorkoutUpdatesExercisesNotStarted() throws {
        let gym = try Gym()
        goodBench(gym)
        goodBench(gym)
        gym.skipTo(.b)
        gym.phone.start()
        #expect(gym.state[.benchB]?.weight == 190)
        gym.phone.correct(gym.phone.log.workouts[1].id, .benchB, 1, weight: 185, reps: 6, repsLeft: 2, note: "")
        #expect(gym.state[.benchB]?.weight == 185)
        #expect(gym.watch.session?.state[.benchB]?.weight == 185)
    }

    @Test func myWeightsCountTodayOnlyBeforeTheExerciseStarts() throws {
        let gym = try Gym()
        gym.skipTo(.b)
        gym.phone.start()
        gym.lift()
        #expect(gym.phone.setWeight(100, .row, .row))
        #expect(gym.state[.row]?.weight == 100)
        #expect(!gym.phone.setWeight(195, .benchB, .bench))
        #expect(gym.state[.benchB]?.weight == 185)
        while gym.state.current != nil { gym.lift() }
        #expect(gym.phone.session!.questions(now: gym.time).isEmpty)
        gym.phone.finish()
        #expect(gym.phone.nextWeight(.benchB, .bench)?.weight == 195)
        #expect(gym.phone.nextWeight(.row, .row)?.weight == 100)
    }

    @Test func fourWeekBreakIsDated() throws {
        let gym = try Gym()
        gym.workout()
        gym.days(1)
        gym.phone.reportBackPain(daysAgo: 0)
        #expect(gym.phone.backBreaks.breaks.map(\.0) == [.squat])
        #expect(gym.phone.backBreaks.breaks.first?.1 == gym.phone.today + 28)
        #expect(gym.phone.plan.asksAboutBack)
    }

    @Test func twoNoAnswersEndTheBackQuestion() throws {
        let gym = try Gym()
        gym.phone.reportBackPain(daysAgo: 6)
        #expect(gym.phone.backBreaks.breaks.isEmpty)
        for answer in [false, nil, false] as [Bool?] {
            #expect(gym.phone.plan.asksAboutBack)
            gym.phone.backHurts = answer
            gym.workout()
            gym.days(2)
        }
        #expect(!gym.phone.plan.asksAboutBack)
    }

    @Test func slippingIsAskedOnceAndSkipsFourthSets() throws {
        for yes in [true, false] {
            let gym = try Gym()
            var asked = 0
            for drop in 0..<4 {
                for letter in [Letter.a, .b] {
                    gym.skipTo(letter)
                    gym.phone.start()
                    while let ref = gym.state.current?.ref {
                        gym.lift(max(1, gym.state[ref.slot]!.now.reps.upperBound - 1 - drop), left: 2)
                    }
                    let questions = gym.phone.session!.questions(now: gym.time)
                    if questions.contains(where: { $0.id == "fourthSets" }) {
                        asked += 1
                        if yes { gym.act(.phone, .answeredFourthSets(skip: true)) }
                    }
                    gym.phone.finish()
                    gym.days(2)
                }
                if asked > 0 { break }
            }
            #expect(asked == 1)
            gym.skipTo(.a)
            #expect(gym.phone.plan.slots[0].prescription?.sets == (yes ? 3 : 4))
        }
    }

    @Test func nextTimeExplainsEveryExercise() throws {
        let gym = try Gym()
        gym.skipTo(.b)
        gym.phone.start()
        gym.act(.phone, .replaced(.row))
        gym.act(.phone, .skipped((1...3).map { SetRef(.curl, $0) }, .shortOnTime))
        while gym.state.current != nil { gym.lift(left: 3) }
        gym.phone.finish()
        let next = gym.phone.log.nextTime(after: gym.phone.memory.nextTime!)
        #expect(next.map(\.slot) == [.benchB, .row, .triceps, .curl])
        #expect(next[0].upFrom == 185 && next[0].weight == 190)
        #expect(next[1].reason == "You did another chest-pad row today, so this stays the same.")
        #expect(next[3].reason == "Not done today, so nothing changes.")
        #expect(next.allSatisfy { !$0.reason.isEmpty })
    }

    @Test func findingAWeight() throws {
        let gym = try Gym(Settings())
        gym.skipTo(.d)
        gym.phone.start()
        gym.act(.phone, .picked(.lateralRaise))
        #expect(gym.state[.lateralRaise]!.isFinding)
        #expect(gym.state[.lateralRaise]!.weight == 20)
        gym.act(.phone, .changedWeight(.lateralRaise, 30))
        gym.lift(12, left: 4)
        #expect(gym.state[.lateralRaise]!.weight == 35)
        #expect(gym.state[.lateralRaise]!.findingAdvice == "That was easy. Try 35 lb.")
        #expect(gym.watch.session?.state[.lateralRaise]?.weight == 35)
        gym.act(.phone, .picked(.lateralRaise))
        gym.lift(11, left: 1)
        #expect(gym.state[.lateralRaise]!.weight == 35)
        gym.act(.phone, .picked(.lateralRaise))
        gym.lift(6, left: 0)
        while gym.state.current != nil { gym.lift() }
        #expect(gym.phone.session!.questions(now: gym.time).isEmpty)
        gym.phone.finish()
        #expect(gym.phone.nextWeight(.lateralRaise, .lateralRaise)?.weight == 35)
    }

    @Test func afterTimeOff() throws {
        let gym = try Gym()
        gym.skipTo(.b)
        gym.workout()
        gym.days(28)
        gym.skipTo(.b)
        let bench = gym.phone.plan.slots[0].prescription!
        #expect(bench.weight! < 185)
        #expect(bench.reason.contains("lighter workout"))
        gym.workout()
        #expect(gym.phone.nextWeight(.benchB, .bench)?.weight == 185)
        gym.days(60)
        gym.skipTo(.b)
        #expect(gym.phone.plan.slots[0].prescription?.target == .find(old: 185))
        gym.phone.start()
        #expect(gym.state[.benchB]!.weight == 125)
    }

    @Test func aGentleStart() throws {
        var settings = invented
        settings.gentleStarts[.triceps] = .init(workouts: 5, sets: 1, repsLeft: 4)
        let gym = try Gym(settings)
        gym.skipTo(.b)
        gym.phone.start()
        #expect(gym.state[.triceps]!.normalSets == 1)
        #expect(gym.state[.triceps]!.now.targetLabel == "15 reps · 4 RIR")
        while gym.state.current != nil { gym.lift() }
        #expect(gym.state.doneCount == 11)
    }

    @Test func aDroppedExerciseLeavesTheList() throws {
        var settings = invented
        settings.repeatedPain[.crunch] = .drop
        let gym = try Gym(settings)
        for _ in 1...2 {
            gym.skipTo(.c)
            gym.phone.start()
            gym.act(.phone, .picked(.crunch))
            gym.lift()
            gym.act(.phone, .hurt(.crunch, .crunch, .elsewhere, .stopped, weight: 80))
            while gym.state.current != nil { gym.lift() }
            gym.phone.finish()
            gym.days(7)
        }
        gym.skipTo(.c)
        #expect(!gym.phone.order.contains { $0.slots.contains(.crunch) })
        #expect(gym.phone.log.nextTime(after: gym.phone.log.workouts[1].id).last?.isPaused == true)
    }
}
