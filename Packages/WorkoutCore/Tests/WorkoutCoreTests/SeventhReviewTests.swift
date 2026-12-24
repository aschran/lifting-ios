import Foundation
import Testing
@testable import WorkoutCore

@MainActor private extension Gym {
    func rest7() { while state.current != nil { lift() } }
    func until7(_ s: Slot) { while let c = state.current, c.ref.slot != s { lift() } }
}

/// What a seventh independent review found.
@MainActor @Suite struct FoundInSeventhReview {
    // Undo start after reporting back pain on an earlier exercise.
    @Test func a_undoStartAfterBackPain() throws {
        let g = try Gym(); g.skipTo(.c); g.phone.start(); g.until7(.hipExtension)
        if case .warmUp = g.state.phase { g.act(.phone, .warmedUp(.hipExtension)) }
        g.act(.phone, .started(SetRef(.hipExtension, 1), at: g.time))
        g.act(.phone, .hurt(.legExtension, .legExtension, .lowerBack, .afterwards, weight: 100))
        g.act(.phone, .undidStart)
        #expect(g.state[.hipExtension]!.exercise == .hipThrust)
        g.act(.phone, .started(SetRef(.hipExtension, 1), at: g.time)); g.wait(30); g.log(12, left: 2)
        #expect(g.state[.hipExtension]!.doneSets[0].set.exercise == .hipThrust)
    }
    // The phone app is closed by iOS in the middle of a workout and opens again, connected.
    @Test func b_relaunchDuringWorkoutUploads() async throws {
        let g = try Gym()
        #expect(await g.phone.connect(g.github.goodKey))
        g.workout(); await g.phone.upload(); g.days(2)
        g.phone.start(); g.lift(); g.lift()
        g.restartPhone()
        let before = g.github.allWrites.count
        let task = Task { await g.phone.upload() }
        for _ in 0..<200 { await Task.yield(); try await Task.sleep(for: .milliseconds(5)); if !g.phone.isUploading { break } }
        let n = g.github.allWrites.count - before
        g.github.trouble = .offline
        await task.value
        #expect(n <= 1)
    }
    // Pain weight corrected later; then relaunch.
    @Test func c_painTwiceAfterRelaunch() throws {
        let g = try Gym(); g.phone.start(); g.until7(.facePull)
        g.act(.phone, .hurt(.legCurl, .legCurl, .elsewhere, .afterwards, weight: 90)); g.rest7(); g.phone.finish()
        let id = g.phone.log.workouts[0].id
        for n in 1...3 { _ = g.phone.correct(id, .legCurl, n, weight: 80, reps: 9, repsLeft: 1, note: "") }
        let w = g.phone.nextWeight(.legCurl, .legCurl)!.weight
        #expect(g.phone.log[id]![.legCurl]!.pain.count == 1)
        g.restartPhone()
        #expect(g.phone.log[id]![.legCurl]!.pain.count == 1)
        #expect(g.phone.nextWeight(.legCurl, .legCurl)!.weight == w)
    }
    // Pain was in set 3. Set 1 had really been lighter.
    @Test func d_otherSetCorrected() throws {
        let g = try Gym(); g.phone.start(); g.until7(.facePull)
        g.act(.phone, .hurt(.legCurl, .legCurl, .elsewhere, .afterwards, weight: 90))
        g.act(.phone, .corrected(SetRef(.legCurl, 1), weight: 60, reps: 12, repsLeft: 3))
        g.rest7(); g.phone.finish()
        #expect(g.phone.nextWeight(.legCurl, .legCurl)!.weight! == 60)
    }

    // The same, and then the workout ends.
    @Test func b2_endsWithTheWorkout() async throws {
        let g = try Gym()
        #expect(await g.phone.connect(g.github.goodKey))
        g.workout(); await g.phone.upload(); g.days(2)
        g.phone.start(); g.lift(); g.lift()
        g.restartPhone()
        let task = Task { await g.phone.upload() }
        try await Task.sleep(for: .milliseconds(300))
        g.rest7(); g.phone.finish()
        await task.value
        await g.phone.upload()
        #expect(g.phone.waiting == 0)
    }
    // Control: no relaunch.
    @Test func b3_noRelaunch() async throws {
        let g = try Gym()
        #expect(await g.phone.connect(g.github.goodKey))
        g.workout(); await g.phone.upload(); g.days(2)
        g.phone.start(); g.lift(); g.lift()
        let before = g.github.allWrites.count
        await g.phone.upload()
        #expect(g.github.allWrites.count == before)
    }
    // Same as a, for squats, with an earlier leg curl.
    @Test func a2_squats() throws {
        let g = try Gym(); g.phone.start()
        g.act(.phone, .ordered(g.state.order(doingFirst: Station([.facePull])))); g.until7(.squat)
        g.act(.phone, .warmedUp(.squat)); g.act(.phone, .started(SetRef(.squat, 1), at: g.time))
        g.act(.phone, .hurt(.facePull, .facePull, .lowerBack, .afterwards, weight: 30))
        g.act(.watch, .undidStart)
        #expect(g.watch.session!.state[.squat]!.exercise == .beltSquat)
    }
    // Three pain-free leg curl sets, the last hurt. Then a typing slip in set 1 is made and fixed.
    @Test func d2_slipAndFix() throws {
        let g = try Gym(); g.phone.start(); g.until7(.facePull)
        g.act(.phone, .hurt(.legCurl, .legCurl, .elsewhere, .afterwards, weight: 90))
        g.act(.phone, .corrected(SetRef(.legCurl, 3), weight: 9, reps: 12, repsLeft: 1))
        g.act(.phone, .corrected(SetRef(.legCurl, 3), weight: 90, reps: 12, repsLeft: 1))
        g.rest7(); g.phone.finish()
        #expect((75..<90).contains(g.phone.nextWeight(.legCurl, .legCurl)!.weight!))
    }
}
