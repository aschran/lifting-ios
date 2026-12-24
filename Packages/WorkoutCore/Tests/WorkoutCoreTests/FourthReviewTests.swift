import Foundation
import Testing
@testable import WorkoutCore

/// What a fourth independent review found.
@MainActor @Suite struct FoundInFourthReview {
    func without(_ s: Slot, _ e: Exercise) -> Settings { var x = invented; x.startingWeights[.init(s, e)] = nil; return x }
    func until(_ g: Gym, _ s: Slot) { while g.state.current!.ref.slot != s { g.lift() } }

    // Finding a weight: it hurt, he went lighter, that felt fine and easy.
    @Test func a_findingGoesBackToTheWeightThatHurt() throws {
        let g = try Gym(without(.lateralRaise, .lateralRaise)); g.skipTo(.d); g.phone.start(); until(g, .lateralRaise)
        g.act(.phone, .changedWeight(.lateralRaise, 50)); g.lift(12, left: 1)
        g.act(.phone, .hurt(.lateralRaise, .lateralRaise, .elsewhere, .wentLighter, weight: g.state[.lateralRaise]!.weight))
        g.act(.phone, .changedWeight(.lateralRaise, 45)); g.lift(12, left: 4)
        let next = g.state[.lateralRaise]!
        #expect(next.weight < 50)
    }
    // Pain before the first set logged while still finding, second session.
    @Test func b_startVeryLightIsTheWeightThatHurt() throws {
        let g = try Gym(without(.lateralRaise, .lateralRaise)); g.skipTo(.d); g.phone.start(); until(g, .lateralRaise)
        for _ in 1...3 { if g.state[.lateralRaise]!.doneSets.isEmpty { g.act(.phone, .changedWeight(.lateralRaise, 50)) }; g.lift(5, left: 0) }
        g.phone.finish(); g.days(7); g.skipTo(.d)
        g.phone.start(); until(g, .lateralRaise)
        let hurt = g.state[.lateralRaise]!.weight
        g.act(.phone, .hurt(.lateralRaise, .lateralRaise, .elsewhere, .stopped, weight: hurt)); g.phone.finish(); g.days(7); g.skipTo(.d)
        let line = g.phone.preview[.lateralRaise]!
        #expect(line.weight < hurt)
    }
    // Climbing back from back pain; new back pain from hip extensions, 4 days after squats.
    @Test func c_backPainWhileClimbing() throws {
        let g = try Gym()
        g.workout(); g.days(1); g.phone.reportBackPain(daysAgo: 0)
        var last = 0.0
        for _ in 0..<60 {
            g.days(2); if g.phone.plan.asksAboutBack { g.phone.backHurts = false }
            let isA = g.phone.letter == .a
            g.workout()
            if isA, let w = g.phone.log.workouts.last![.squat]!.sets.first(where: { $0.exercise == .squat })?.weight { last = w; if w > 175 { break } }
        }
        g.days(2); g.workout(); g.days(2); #expect(g.phone.letter == .c); g.workout(); g.days(1)
        g.phone.reportBackPain(daysAgo: 0)
        #expect(g.phone.savedWeight(.squat, .squat)! <= last * 0.78)
    }
    // Lighter comeback after 4 weeks off, then back pain from hip extensions.
    @Test func d_backPainAfterLighterComeback() throws {
        let g = try Gym(); g.workout(); g.days(28); g.skipTo(.a); g.workout()
        let last = g.phone.log.workouts.last![.squat]!.sets[0].weight!
        g.days(3); g.skipTo(.c); g.workout(); g.days(1); g.phone.reportBackPain(daysAgo: 0)
        #expect(g.phone.savedWeight(.squat, .squat)! <= last * 0.78)
    }
    // Eight weeks off: bench on D two days after B was found again.
    @Test func e_benchDAfterEightWeeks() throws {
        let g = try Gym(); g.skipTo(.b); g.workout(); g.days(2); g.skipTo(.d); g.workout()
        g.days(70); g.skipTo(.b); g.phone.start()
        while let c = g.state.current { if c.ref.slot == .benchB { g.lift(8, left: 2) } else { g.lift() } }
        g.phone.finish()
        g.days(2); g.skipTo(.d)
        let d = g.phone.preview[.benchD]!
        #expect(d.weight < 170)
    }
    @Test func g_unreadableChangesInTheLog() async throws {
        let g = try Gym(); _ = await g.phone.connect(g.github.goodKey)
        g.phone.setWeight(200, .benchB, .bench); await g.phone.upload()
        // Another phone with a newer app, or a slip by hand, adds something this app can't read.
        var list = try JSONSerialization.jsonObject(with: g.github.files[GitHubLog.changesPath]!) as! [[String: Any]]
        list.append(["id": UUID().uuidString, "at": "2030-01-01T10:00:00+00:00", "type": "somethingNew"])
        list.append(["id": "7D6B1B0E-0000-4000-8000-000000000001", "at": "2030-01-01T10:00:00+00:00", "type": "backPain", "began": "2030-01-01"])
        g.github.files[GitHubLog.changesPath] = try JSONSerialization.data(withJSONObject: list)
        g.days(1); await g.phone.upload()
        g.phone.setWeight(105, .row, .row); await g.phone.upload()
        let text = String(decoding: g.github.files[GitHubLog.changesPath]!, as: UTF8.self)
        #expect(text.contains("7D6B1B0E"))
    }
    @Test func h_unreadableWorkoutInTheLog() async throws {
        let g = try Gym(); _ = await g.phone.connect(g.github.goodKey); g.workout(); await g.phone.upload()
        let path = g.github.files.keys.first { $0.contains("workouts/") }!
        g.github.files[path] = Data("{ not json".utf8)
        let h = try Gym(); h.github.files = g.github.files
        let ok = await h.phone.connect(h.github.goodKey)
        #expect(h.phone.unreadableInLog == 1)
    }
    @Test func i_reopeningKeepsCorrections() throws {
        let g = try Gym(); g.phone.start(); while g.state.current!.ref.slot != .facePull { g.lift(on: .watch) }
        g.lift(on: .watch); g.lift(on: .watch)
        g.linked = false
        // The Watch goes on slowly; the phone gives up after two hours.
        g.wait(3500); g.lift(9, on: .watch); g.wait(1000)
        g.act(.watch, .unskipped([])); g.wait(1700); g.act(.watch, .noted(SetRef(.squat, 1), "slow")); g.wait(1500)
        g.phone.checkForForgottenWorkout()
        let id = g.phone.log.workouts[0].id
        _ = g.phone.correct(id, .squat, 1, weight: 215, reps: 7, repsLeft: 2, note: "")
        g.linked = true; g.sync()
        let set = g.phone.log[id]?[.squat]?.sets[0]
        #expect((set?.weight ?? g.phone.session?.state[.squat]?.sets[1]?.performance?.weight) == 215)
    }
    @Test func j_rowWarmUpInFinishTime() throws {
        let g = try Gym(); g.skipTo(.b); let p = g.phone.preview
        var copy = p; copy[.row]!.warmedUp = true
        #expect(Pace().remaining(p, now: g.time) == Pace().remaining(copy, now: g.time))
    }
    @Test func k_findingSquatsAgainHasNoWarmUp() throws {
        let g = try Gym(); g.workout(); g.days(70); g.skipTo(.a); g.phone.start()
        #expect(g.state.phase != .ready)
    }
    @Test func l_goAnywayAfterPain() throws {
        let g = try Gym(); g.skipTo(.d); g.phone.start(); until(g, .lateralRaise); g.lift()
        g.act(.phone, .hurt(.lateralRaise, .lateralRaise, .elsewhere, .stopped, weight: 40)); g.phone.finish()
        let n = g.phone.log.nextTime(after: g.phone.log.workouts[0].id).first { $0.slot == .lateralRaise }!
        #expect(n.bigStep.map { $0 < 40 } ?? true)
    }
}
