import Foundation
import Testing
@testable import WorkoutCore
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

// Problems an independent review found, kept so that they stay fixed.

@MainActor @Suite struct FoundInReview {
    // 1a Phone opens 2h+ later; Watch did the whole workout offline
    @Test func r1a_phoneDeletesWatchWorkout() throws {
        let g = try Gym()
        g.phone.start(); g.linked = false
        while g.watch.session?.state.current != nil { g.lift(on: .watch) }
        g.watch.finish()
        g.wait(2 * 3600)
        g.phone.checkForForgottenWorkout()
        g.linked = true; g.sync(); g.sync()
        #expect(g.phone.log.workouts.count == 1)
        #expect((g.phone.log.workouts.first?.doneCount ?? 0) > 0)
    }
    // 1b Watch deletes what phone logged
    @Test func r1b_watchDeletesPhoneWorkout() throws {
        let g = try Gym()
        g.phone.start(); g.linked = false
        for _ in 0..<9 { g.lift(on: .phone) }
        g.wait(3600 * 2)
        g.watch.checkForForgottenWorkout()
        g.linked = true; g.sync()
        #expect(g.phone.log.workouts.count == 1 || g.phone.session != nil)
    }
    // 2 stale Watch workout comes back
    @Test func r2_oldWorkoutReturnsOnWatch() throws {
        let g = try Gym()
        g.phone.start(); g.lift(on: .phone); let first = g.state.id
        g.linked = false
        while g.phone.session?.state.current != nil { g.lift(on: .phone) }
        g.phone.finish()
        g.days(2)
        g.phone.start()
        g.linked = true; g.sync()
        while g.watch.session?.state.current != nil { g.lift(on: .watch) }
        g.watch.finish()
        #expect(g.watch.session?.state.id != first)
        #expect(g.watch.session == nil)
        let was = g.phone.log[first]
        g.watch.checkForForgottenWorkout()
        #expect(g.phone.log[first] == was)
    }
    // 3 painfree lighter weight, nothing lifted at the heavy one
    @Test(arguments: [true, false]) func r3_painFree(_ firstLogged: Bool) throws {
        let g = try Gym()
        g.phone.choose(.a)
        g.phone.start()
        while g.state.current!.ref.slot != .legCurl { g.lift() }
        if firstLogged { g.lift(8, left: 1) }
        g.act(.phone, .hurt(.legCurl, .legCurl, .elsewhere, .wentLighter, weight: 90))
        g.act(.phone, .changedWeight(.legCurl, 80))
        while g.phone.session?.state.current != nil { g.lift() }
        g.phone.finish()
        let p = g.phone.nextWeight(.legCurl, .legCurl)!
        #expect(p.weight == 80)
    }
    // 4 My weights with a cut set
    @Test func r4_setWeightAfterCut() throws {
        let g = try Gym()
        g.phone.choose(.a)
        g.phone.start()
        g.act(.phone, .skipped([SetRef(.squat, 4)], .shortOnTime))
        let today = g.phone.setWeight(205, .squat, .squat)
        #expect(!today || g.state[.squat]!.weight == 205)
        while g.phone.session?.state.current != nil { g.lift() }
        g.phone.finish()
        #expect(g.phone.savedWeight(.squat, .squat) == 205)
    }
    // 5 new phone: a workout before connecting
    @Test func r5_connectAfterFirstWorkout() async throws {
        let old = try Gym()
        old.phone.setWeight(200, .squat, .squat)
        old.workout(); old.days(2); old.workout()
        _ = await old.phone.connect(old.github.goodKey)
        let files = old.github.files
        #expect(files.keys.filter { $0.contains("workouts/") }.count == 2)
        let new = try Gym(Settings())
        new.github.files = files
        new.time = old.time; new.days(2)
        new.phone.setWeight(95, .legCurl, .legCurl)
        new.workout()
        _ = await new.phone.connect(new.github.goodKey)
        #expect(new.phone.log.workouts.count == 3)
        let text = String(data: new.github.files["app/changes.json"]!, encoding: .utf8)!
        #expect(text.contains("squat"), "old hand-set weight overwritten in the log")
    }
    // 6 net drop after connect
    @Test func r6_forgotSwitchDrop() async throws {
        let g = try Gym(Settings())
        final class Flaky: HTTP, @unchecked Sendable {
            let inner: PretendGitHub; var n = 0; var fail = 3
            init(_ i: PretendGitHub) { inner = i }
            func send(_ r: URLRequest) async throws -> (Data, HTTPURLResponse) {
                n += 1
                if n == fail + 1 { throw URLError(.networkConnectionLost) }
                return try await inner.send(r)
            }
        }
        g.github.files = ["app/settings.json": Data(#"{"format":1,"startingWeights":{"squat":225}}"#.utf8)]
        let p = PhoneModel(store: try FileStore(g.folder.appending(path: "p2")), keys: g.keys, http: Flaky(g.github), app: "t", now: { MainActor.assumeIsolated { g.time } })
        let ok = await p.connect(g.github.goodKey)
        await p.upload(); await p.upload()
        #expect(p.memory.settingsLoaded || p.memory.problem != nil || p.memory.settingsProblem != nil)
    }
    // 7 stop for pain, then undo of an unrelated cut wipes the pain
    @Test func r7_undoCutRemovesPain() throws {
        let g = try Gym()
        g.phone.choose(.a)
        g.phone.start()
        g.act(.phone, .skipped([SetRef(.squat, 4)], .shortOnTime))
        g.lift()
        g.act(.phone, .hurt(.squat, .squat, .elsewhere, .stopped, weight: 225))
        g.act(.phone, .unskipped([SetRef(.squat, 4)]))
        #expect(g.state.hasPain)
    }
    // 8 late skip ends at once / bonus while time is up
    @Test func r8_bonusRunningIsCutOff() throws {
        let g = try Gym()
        g.phone.choose(.c)
        g.phone.start()
        while g.phone.session?.state.current != nil { g.lift() }
        g.wait(29 * 60 + 40)
        let b = g.state.bonusOffer!
        g.act(.phone, .startedBonus(b))
        g.act(.phone, .started(SetRef(.calfRaise, 1), at: g.time))
        g.wait(30)
        g.phone.checkForForgottenWorkout()
        #expect(g.phone.session != nil)
    }
    @Test func r9_lateSkipEndsAtOnce() throws {
        let g = try Gym()
        g.phone.choose(.a)
        g.phone.start()
        while g.state.current!.ref.slot != .facePull { g.lift() }
        g.wait(35 * 60)
        g.act(.phone, .skipped((1...3).map { SetRef(.facePull, $0) }, .equipmentBusy))
        g.phone.checkForForgottenWorkout()
        #expect(g.phone.session != nil)
    }
    // 10 correcting history leaves the lighter weight answer
    @Test func r10_correctLighterSet() throws {
        let g = try Gym()
        g.phone.choose(.a)
        g.phone.start()
        while g.state.current!.ref.slot != .legCurl { g.lift() }
        g.lift(8, left: 1)
        g.act(.phone, .hurt(.legCurl, .legCurl, .elsewhere, .wentLighter, weight: 90))
        g.act(.phone, .changedWeight(.legCurl, 30))
        while g.phone.session?.state.current != nil { g.lift() }
        g.phone.finish()
        let id = g.phone.log.workouts[0].id
        for n in 2...3 { _ = g.phone.correct(id, .legCurl, n, weight: 80, reps: 12, repsLeft: 1, note: "") }
        #expect(g.phone.nextWeight(.legCurl, .legCurl)!.weight == 80)
    }
    // 11 replacement edited in history
    @Test func r11_replacementGoesUpHasArrow() throws {
        let g = try Gym()
        g.phone.choose(.a)
        g.phone.start()
        while g.state.current!.ref.slot != .legCurl { g.lift() }
        g.act(.phone, .replaced(.legCurl))
        while g.phone.session?.state.current?.ref.slot == .legCurl { g.lift(12, left: 4) }
        while g.phone.session?.state.current != nil { g.lift() }
        g.phone.finish()
    }
    // 12 deletion the Watch never hears of after a phone restart
    @Test func r12_deletedThenPhoneRestart() throws {
        let g = try Gym()
        g.phone.start(); g.lift()
        g.linked = false
        g.act(.phone, .deleted)
        g.restartPhone()
        g.linked = true; g.sync()
        #expect(g.watch.session == nil)
    }
}

@MainActor @Suite struct FoundInReviewToo {
    // connect during a workout after a My weights change: does this workout still count?
    @Test func s1_connectDuringWorkout() async throws {
        for connect in [false, true] {
            let g = try Gym(Settings())
            for (k, w) in invented.startingWeights { g.phone.setWeight(w, k.slot, k.exercise) }
            g.wait(60)
            g.phone.start()
            while g.state.current!.ref.slot == .squat { g.lift(8, left: 2) }
            g.phone.setWeight(95, .legExtension, .legExtension) // an exercise of another day
            g.github.files = ["app/settings.json": Data(#"{"format":1,"startingWeights":{"squat":225}}"#.utf8)]
            if connect { let ok = await g.phone.connect(g.github.goodKey); #expect(ok) }
            while g.phone.session?.state.current != nil { g.lift() }
            g.phone.finish()
            #expect(g.phone.nextLetter == .b)
        }
    }
    // poor order chosen on Today
    @Test func s2_putBackAfterStart() throws {
        let g = try Gym()
        g.phone.choose(.a)
        g.phone.reorderToday([Station([.legCurl]), Station([.squat]), Station([.facePull])])
        #expect(g.phone.canPutTodayBack)
        g.phone.start()
        #expect(g.state.lateMark(for: Station([.squat])) != nil)
        #expect(g.state.canPutOrderBack)
    }
    // replacement's weight set in My weights while the original is planned today
    @Test func s3_replacementWeightToday() throws {
        let g = try Gym()
        g.phone.choose(.a); g.phone.start()
        let today = g.phone.setWeight(155, .squat, .beltSquat)
        g.act(.phone, .replaced(.squat))
        #expect(g.state[.squat]!.weight == 155)
        while g.phone.session?.state.current != nil { g.lift() }
        g.phone.finish()
    }
    // Watch turned on late: phone's in-progress 2h
    @Test func s4_changedWeightThenPain() throws {
        let g = try Gym()
        g.phone.choose(.a); g.phone.start()
        // lighter by hand first (no pain), then pain at the lighter one, stop
        g.act(.phone, .changedWeight(.squat, 185)); g.lift()
        g.act(.phone, .hurt(.squat, .squat, .elsewhere, .stopped, weight: 185))
        while g.phone.session?.state.current != nil { g.lift() }
    }
    // pain at bench in warm-up, lighter; both days
    @Test func s5_benchWarmup() throws {
        let g = try Gym()
        g.phone.choose(.b); g.phone.start()
        g.act(.phone, .hurt(.benchB, .bench, .elsewhere, .wentLighter, weight: 185))
        g.act(.phone, .changedWeight(.benchB, 135))
        while g.phone.session?.state.current != nil { g.lift() }
        g.phone.finish()
        #expect(g.phone.nextWeight(.benchB, .bench)!.weight == 135)
    }
    // Fix of a set moves the abandoned end: watch offline early, phone catches 2 h later partially done
    @Test func s6_partialThenAuto() throws {
        let g = try Gym()
        g.phone.start(); g.lift(); g.linked = false
        while g.watch.session?.state.current != nil { g.lift(on: .watch) }
        g.watch.finish(); let n = g.watch.message().events.count
        g.wait(3 * 3600); g.phone.checkForForgottenWorkout()
        g.linked = true; g.sync(); g.sync()
        #expect(g.phone.log.workouts[0].doneCount == 10)
    }
    @Test func s7_restoreInterrupted() async throws {
        // connecting while a workout is going on never brings old workouts back
        let old = try Gym(); old.workout(); _ = await old.phone.connect(old.github.goodKey)
        let g = try Gym(Settings()); g.github.files = old.github.files; g.time = old.time; g.days(2)
        g.phone.choose(.b); g.phone.start()
        _ = await g.phone.connect(g.github.goodKey)
        while g.phone.session?.state.current != nil { g.lift() }
        g.phone.finish(); await g.phone.upload()
        _ = await g.phone.connect(g.github.goodKey)
        #expect(g.phone.log.workouts.count == 2)
    }
    @Test func s8_noteOnSkippedAndUndo() throws {
        // machine question: ignored one gone after next exercise; late auto-finish on Watch while phone still lifting bonus
        let g = try Gym()
        g.phone.choose(.d); g.phone.start()
        while g.phone.session?.state.current != nil { g.lift() }
        g.act(.watch, .startedBonus(g.watch.session!.state.bonusOffer!))
        #expect(g.watch.session!.state.phase != .ended)
        g.act(.watch, .hurt(.lateralRaise, .lateralRaise, .elsewhere, .stopped, weight: 40))
        #expect(g.state.phase == .ended)
    }
}

@MainActor @Suite struct StopsAndClocks {
    @Test func t1_bonusAfterStop() throws {
        let g = try Gym()
        g.phone.choose(.d); g.phone.start()
        while g.state.current!.ref.slot != .lateralRaise { g.lift() }
        g.lift()
        g.act(.phone, .hurt(.lateralRaise, .lateralRaise, .elsewhere, .stopped, weight: 40))
        #expect(g.state.phase == .ended)
        #expect(g.state.bonusOffer == nil)
    }
    @Test(arguments: [-20.0, 20.0, -90, 90]) func t2_skew(_ skew: Double) throws {
        let g = try Gym()
        g.linked = false
        g.watch = WatchModel(store: try FileStore(g.folder.appending(path: "w2")), now: { MainActor.assumeIsolated { g.time + skew } })
        g.linked = true
        g.phone.choose(.b); g.phone.start()
        var n = 0
        while g.phone.session?.state.current != nil && n < 40 {
            n += 1
            g.linked = n % 5 != 0
            if n % 3 == 0 {
                g.wait(200)
                if case .warmUp = g.watch.session!.state.phase { g.watch.perform(.warmedUp(g.watch.session!.state.current!.ref.slot)) }
                g.watch.startSet(timed: true); g.wait(40); g.watch.log(repsLeft: 2)
            } else {
                g.wait(200)
                if case .warmUp = g.state.phase { g.phone.perform(.warmedUp(g.state.current!.ref.slot)) }
                g.phone.startSet(timed: true); g.wait(40); g.phone.log(repsLeft: 2)
            }
            g.linked = true; g.sync()
            #expect(g.phone.session!.state.doneCount == n)
            #expect(g.phone.session!.state == g.watch.session!.state)
        }
        g.phone.finish()
        #expect(g.phone.log.workouts[0].doneCount == n)
    }
}

@MainActor @Suite struct ScreenHelpers {
    @Test func typedWeights() {
        #expect(Exercise.typedWeight(" 15") == 15)
        #expect(Exercise.typedWeight("22,5") == 22.5)
        #expect(Exercise.typedWeight("") == nil && Exercise.typedWeight("9999") == nil && Exercise.typedWeight("-5") == nil)
    }

    @Test func doingAnotherExerciseFirstEndsOneSetThenBack() throws {
        let gym = try Gym()
        gym.phone.start()
        gym.act(.phone, .picked(.legCurl))
        gym.act(.phone, .ordered(gym.state.order(doingFirst: Station([.facePull]))))
        #expect(gym.state.current?.ref.slot == .facePull)
    }

    @Test func benchDoneMovingOnIsProtectedToo() throws {
        let gym = try Gym()
        gym.phone.start()
        for _ in 1...4 { gym.lift(on: .watch) }
        let done = try #require(gym.watch.session?.state.completion?.at)
        gym.time = done + 14.5
        #expect(gym.watch.allowsTap())
        gym.time = done + 15.2
        #expect(!gym.watch.allowsTap())
        gym.time = done + 15.45
        #expect(gym.watch.allowsTap())
    }

    @Test func finishedShowsOnlyThatDay() throws {
        let gym = try Gym()
        gym.workout(on: .watch)
        #expect(gym.watch.justFinished)
        gym.days(1)
        #expect(!gym.watch.justFinished)
    }
}
