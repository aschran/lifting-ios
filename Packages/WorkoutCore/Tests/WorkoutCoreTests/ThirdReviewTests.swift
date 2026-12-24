import Foundation
import Testing
@testable import WorkoutCore

/// What a third independent review found.
@MainActor @Suite struct FoundInThirdReview {
    // Today: answers given while the hourly check of the log is running.
    @Test func a_answersOnTodayAreWiped() async throws {
        let g = try Gym()
        #expect(await g.phone.connect(g.github.goodKey))
        g.workout(); g.days(1); g.phone.reportBackPain(daysAgo: 0)
        g.phone.backHurts = false; g.workout(); await g.phone.upload()
        g.days(2)
        g.phone.choose(.d); g.phone.backHurts = true; g.phone.cutToday(.lastSet(.benchD))
        g.phone.reorderToday(Array(g.phone.order.reversed())); let order = g.phone.order
        await g.phone.upload()
        #expect(g.phone.letter == .d); #expect(g.phone.backHurts == true)
        #expect(!g.phone.cuts.isEmpty); #expect(g.phone.order == order)
    }
    // What that means for squats.
    @Test(arguments: [false, true]) func a2_yesIsLostAndSquatsReturn(_ online: Bool) async throws {
        let g = try Gym()
        #expect(await g.phone.connect(g.github.goodKey))
        g.workout(); g.days(5); g.phone.reportBackPain(daysAgo: 0)
        g.phone.backHurts = false; g.workout(); await g.phone.upload(); g.days(2)
        g.phone.backHurts = true; if online { await g.phone.upload() }; g.workout(); g.days(2)
        g.phone.backHurts = false; g.workout(); g.days(2)
        g.skipTo(.a)
        #expect(g.phone.plan.slots[0].prescription?.exercise == .beltSquat, "online \(online)")
    }
    // The app is closed after the journal is written and before the workout's file is.
    @Test func b_crashBetweenJournalAndFile() throws {
        let g = try Gym(); g.skipTo(.d); g.phone.start(); g.lift(); g.linked = false
        for _ in 0..<3 { g.lift(on: .watch) }
        g.wait(3 * 3600); g.phone.checkForForgottenWorkout()
        #expect(g.phone.log.workouts[0].doneCount == 1)
        g.watch.finish()
        let id = g.phone.log.workouts[0].id
        let store = try FileStore(g.folder.appending(path: "phone"))
        let known = Set(store.events(of: id).map(\.id))
        try store.append(g.watch.message().events.filter { !known.contains($0.id) })   // then the app is closed
        g.linked = true; g.restartPhone(); g.sync(); g.sync(); g.restartPhone(); g.sync()
        #expect(g.phone.log.workouts.first?.doneCount == 4 || g.phone.session?.state.doneCount == 4)
    }
    // Settings arrive late, after an app update, more than an hour after the last check.
    @Test(arguments: [0.0, 3]) func c_lateSettingsAfterUpdate(_ hours: Double) async throws {
        let g = try Gym(Settings())
        #expect(await g.phone.connect(g.github.goodKey))
        g.skipTo(.a); g.workout(); g.days(1)
        await g.phone.upload(); g.restartPhone(logic: 99); await g.phone.upload()
        #expect(g.github.files["app/rules-start.json"] != nil)
        g.wait(hours * 3600)
        g.github.files["app/settings.json"] = Data(#"{"format":1,"startingWeights":{"row":110},"gentleStarts":{"curl":{"workouts":3,"sets":2,"repsLeft":3}},"repeatedPain":{"curl":"drop"}}"#.utf8)
        await g.phone.upload()
        #expect(g.phone.memory.settingsLoaded)
        #expect(g.phone.plan(for: .row) == 110)
        #expect(g.phone.nextWeight(.curl, .curl)?.sets == 2)
    }
    // Machine answer from the Watch for a workout corrected on the phone meanwhile.
    @Test(arguments: [false, true]) func d_lateMachineAnswer(_ note: Bool) throws {
        let g = try Gym(); g.skipTo(.b)
        for _ in 0..<1 { g.workout(); g.days(7); g.skipTo(.b) }
        g.phone.start(); while g.state.current?.ref.slot == .benchB { g.lift() }
        g.linked = false
        for _ in 0..<3 { g.lift(on: .watch) }
        let q = try #require(g.watch.verdict.machineQuestion)
        g.act(.watch, .answeredNextWeight(q.exercise, above: q.above, guess: q.guess, real: 125))
        g.watch.finish()
        g.wait(3 * 3600); g.phone.checkForForgottenWorkout()
        let id = g.phone.log.workouts.last!.id
        if note { _ = g.phone.correct(id, .benchB, 1, weight: 185, reps: 8, repsLeft: 2, note: "x") }
        g.linked = true; g.sync(); g.sync()
        #expect(g.phone.log[id]!.doneCount == 7)
        #expect(g.phone.log[id]!.nextWeights.count == 1)
    }
    // Rule 6: a weight changed partway neither breaks nor adds to a run.
    @Test func e_partwayGood() throws {
        let g = try Gym(); g.skipTo(.b); g.workout(); g.days(7)
        g.skipTo(.b); g.phone.start(); g.lift(8, left: 2); g.lift(7, left: 2)
        g.act(.phone, .changedWeight(.benchB, 175))
        while g.state.current != nil { g.lift() }
        g.phone.finish(); g.days(7); g.skipTo(.b); #expect(g.phone.plan(for: .benchB) == 185); g.workout()
        #expect(g.phone.plan(for: .benchB) == 190)
    }
    @Test func e_partwayTooHeavy() throws {
        let g = try Gym(); func bad() { g.skipTo(.b); g.workout { s, n in s == .benchB ? 4 : nil }; g.days(7) }
        bad(); #expect(g.phone.plan(for: .benchB) == 185)
        g.skipTo(.b); g.phone.start(); g.lift(5, left: 0); g.lift(4, left: 0)
        g.act(.phone, .changedWeight(.benchB, 175))
        while g.state.current != nil { g.lift() }
        g.phone.finish(); g.days(7); bad()
        #expect(g.phone.plan(for: .benchB)! < 185)
    }
    // Back pain starts the day after squats that were already lighter.
    @Test func f_backPainWhileClimbing() throws {
        let g = try Gym(); g.skipTo(.a); g.phone.start(); g.lift(8, left: 2)
        g.act(.phone, .hurt(.squat, .squat, .lowerBack, .switched, weight: 225))
        while g.state.current != nil { g.lift() }
        g.phone.finish()
        for _ in 0..<2 { g.days(3); g.phone.backHurts = false; g.workout() }
        g.days(3); g.skipTo(.a); let used = g.phone.plan(for: .squat)!; g.workout()
        g.days(1); g.phone.reportBackPain(daysAgo: 0)
        for _ in 0..<2 { g.phone.backHurts = false; g.workout(); g.days(3) }
        g.days(30); g.skipTo(.a)
        let back = g.phone.plan(for: .squat)!
        #expect(back <= used * 0.8)
    }
    // Three weeks off, and the lighter weight doesn't exist.
    @Test func i_comebackNotAvailable() throws {
        let g = try Gym(); g.skipTo(.b); g.workout(); g.days(28); g.skipTo(.b)
        #expect(g.phone.plan(for: .row) == 100)
        g.phone.start(); while g.state.current?.ref.slot == .benchB { g.lift() }
        g.act(.phone, .changedWeight(.row, 95)); while g.state.current != nil { g.lift() }
        // Back to 110, or 95 again. Only 100 was missing, and that was never the usual weight.
        #expect(g.phone.verdict.questions == [.weight(.row, .row, used: 95, recommended: 110, canBeMissing: false, isComingBack: false)])
        g.phone.finish()
        #expect(g.phone.plan(for: .row) == 110)
    }
    // Pain, stop, then one more set after all.
    @Test func j_oneMoreSetErasesPain() throws {
        let g = try Gym(); g.skipTo(.b); g.workout(); g.days(7); g.skipTo(.b); g.phone.start()
        for _ in 0..<3 { g.lift(8, left: 2) }
        g.act(.phone, .hurt(.benchB, .bench, .elsewhere, .stopped, weight: 185))
        g.act(.phone, .unskipped([SetRef(.benchB, 4)]))
        while g.state.current != nil { g.lift() }
        g.phone.finish()
        #expect(g.phone.plan(for: .benchB)! < 185)
    }
    @Test func k_reportWipesChoice() throws {
        let g = try Gym(); g.workout(); g.days(1); g.phone.choose(.d); g.phone.reportBackPain(daysAgo: 0)
        #expect(g.phone.letter == .d)
    }

    // Correcting an old set after newer workouts teaches the machine a weight, and that moves today's weight.
    @Test func m_oldCorrectionMovesNewWeight() throws {
        var settings = invented; settings.weights[.row] = Weights(known: [100, 110, 125], for: .row)
        let g = try Gym(settings); g.linked = false
        for _ in 0..<4 { g.skipTo(.b); g.workout { s, n in s == .row ? [12, 10, 9][n - 1] : nil }; g.days(7) }
        g.skipTo(.b); #expect(g.phone.plan(for: .row) == 110)
        let old = g.phone.log.workouts[0]
        #expect(g.phone.log.isSuperseded(old, .row, .row))
        _ = g.phone.correct(old.id, .row, 2, weight: 115, reps: 10, repsLeft: 1, note: "")
        #expect(g.phone.plan(for: .row) == 110)
    }
    // b again, but the late sets reopen the workout. Then the user goes on training.
    @Test func b2_crashThenReopened() throws {
        let g = try Gym(); g.skipTo(.d); g.phone.start(); g.lift(); g.linked = false
        g.wait(3 * 3600); g.phone.checkForForgottenWorkout()
        for _ in 0..<3 { g.lift(on: .watch) }
        let id = g.phone.log.workouts[0].id
        let store = try FileStore(g.folder.appending(path: "phone"))
        let known = Set(store.events(of: id).map(\.id))
        try store.append(g.watch.message().events.filter { !known.contains($0.id) })
        g.linked = true; g.restartPhone(); g.sync(); g.sync()
        #expect(g.phone.session?.state.doneCount == 4 || g.phone.log.workouts.first?.doneCount == 4)
    }

    // "Does your lower back hurt today?" answered, but the workout starts two days later.
    @Test func n_staleAnswer() throws {
        let g = try Gym(); g.workout(); g.days(1); g.phone.reportBackPain(daysAgo: 0)
        g.phone.backHurts = false; g.days(2); g.phone.start()
        #expect(g.state.beginning.backHurts == nil)
    }

    // Pain reported on the Watch for a workout that was corrected on the phone meanwhile.
    @Test func lateWatchPainIsKept() throws {
        let g = try Gym(); g.skipTo(.b); g.phone.start(); g.lift(); g.linked = false
        g.lift(on: .watch)
        g.act(.watch, .hurt(.benchB, .bench, .elsewhere, .stopped, weight: 185))
        while g.watch.session?.state.current != nil { g.lift(on: .watch) }
        g.watch.finish()
        g.wait(3 * 3600); g.phone.checkForForgottenWorkout()
        let id = g.phone.log.workouts.last!.id
        #expect(!g.phone.log[id]!.hasPain)
        _ = g.phone.correct(id, .benchB, 1, weight: 185, reps: 8, repsLeft: 2, note: "x")
        g.linked = true; g.sync(); g.sync()
        #expect(g.phone.log[id]!.hasPain)
        #expect(g.phone.log[id]![.benchB]!.sets[0].note == "x")
        #expect(g.phone.plan(for: .benchB)! < 185)
    }

    // The next workout moves on by itself, unless another was picked.
    @Test func aLateWorkoutMovesTodayOn() async throws {
        let g = try Gym(); #expect(await g.phone.connect(g.github.goodKey))
        g.workout(); await g.phone.upload()
        let other = PhoneModel(store: try FileStore(g.folder.appending(path: "other")), keys: g.keys, http: g.github, app: "t",
                               now: { MainActor.assumeIsolated { g.time } })
        #expect(other.letter == .a)
        #expect(await other.connect(g.github.goodKey))
        #expect(other.letter == .b)
    }

    // The Watch app first opens while a set is being done.
    @Test func aWatchThatHearsOfASetInProgressKnowsItsReps() throws {
        let g = try Gym(); g.linked = false; g.skipTo(.b); g.phone.start()
        g.act(.phone, .started(SetRef(.benchB, 1), at: g.time))
        let watch = WatchModel(store: try FileStore(g.folder.appending(path: "new watch")), now: { MainActor.assumeIsolated { g.time } })
        watch.receive(g.phone.message())
        #expect(watch.draftReps == 8)
    }
}
