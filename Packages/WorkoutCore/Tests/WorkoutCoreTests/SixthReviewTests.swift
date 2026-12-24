import Foundation
import Testing
@testable import WorkoutCore

@MainActor private extension Gym {
    /// The "It hurts"/"It hurt" sheets, line for line. ref = finished set.
    func sixHurt(_ place: Pain.Place, _ response: PainResponse, ref: SetRef? = nil) {
        if let ref, !state.canStillChange(ref) {
            let d = state.set(ref)!.performance!
            act(.phone, .hurt(ref.slot, d.exercise, place, .afterwards, weight: d.weight)); return
        }
        let slot = ref?.slot ?? state.current!.ref.slot, line = state[slot]!
        let w = ref.flatMap { state.set($0)?.performance?.weight } ?? state.weightThatHurts(slot)
        act(.phone, .hurt(slot, line.exercise, place, response, weight: w))
        if response == .wentLighter { act(.phone, .changedWeight(slot, min(line.weight, Finding.lighter(line.exercise, than: w)))) }
    }
    func sixUntil(_ s: Slot) { while let c = state.current, c.ref.slot != s { lift() } }
    func sixRest() { while state.current != nil { lift() } }
}

/// What a sixth independent review found.
@MainActor @Suite struct FoundInSixthReview {
    // A: hip extension set 1 is going on when he reports back pain on the last leg extension set.
    @Test func a_backPainWhileFirstHipSetRuns() throws {
        let g = try Gym(); g.skipTo(.c); g.phone.start(); g.sixUntil(.hipExtension)
        if case .warmUp = g.state.phase { g.act(.phone, .warmedUp(.hipExtension)) }
        g.act(.phone, .started(SetRef(.hipExtension, 1), at: g.time))
        g.sixHurt(.lowerBack, .afterwards, ref: SetRef(.legExtension, 3))
        g.wait(30); g.log(12, left: 2)
        #expect(g.state[.hipExtension]!.exercise == .hipThrust)
    }
    @Test func a2_notRunning() throws {
        let g = try Gym(); g.skipTo(.c); g.phone.start(); g.sixUntil(.hipExtension)
        g.sixHurt(.lowerBack, .afterwards, ref: SetRef(.legExtension, 3))
        #expect(g.state[.hipExtension]!.exercise == .hipThrust)
    }
    // B: set 1 hurt, he went lighter by himself, later reports set 1 with Go lighter.
    @Test func b_goLighterRaisesTheWeight() throws {
        let g = try Gym(); g.phone.start(); g.lift(8)
        g.act(.phone, .changedWeight(.squat, 185)); g.lift(8)
        g.sixHurt(.elsewhere, .wentLighter, ref: SetRef(.squat, 1))
        #expect(g.state[.squat]!.weight <= 185)
    }
    @Test func b2_findingSuggestionRaised() throws {
        var s = invented; s.startingWeights[.init(.legExtension, .legExtension)] = nil
        let g = try Gym(s); g.skipTo(.c); g.phone.start(); g.act(.phone, .changedWeight(.legExtension, 100)); g.lift(7, left: 0)
        let suggested = g.state[.legExtension]!.weight
        g.sixHurt(.elsewhere, .wentLighter, ref: SetRef(.legExtension, 1))
        #expect(g.state[.legExtension]!.weight <= suggested)
    }
    // C: reports pain on a set, then fixes that set's weight.
    @Test func c_fixWeightAfterPain() throws {
        let g = try Gym(); g.phone.start(); g.sixUntil(.legCurl); g.sixUntil(.facePull)
        g.sixHurt(.elsewhere, .afterwards, ref: SetRef(.legCurl, 3))
        g.act(.phone, .corrected(SetRef(.legCurl, 3), weight: 80, reps: 9, repsLeft: 1))
        g.sixRest(); g.phone.finish()
        #expect(g.phone.nextWeight(.legCurl, .legCurl)!.weight! < 80)
    }
    @Test func c2_fixAllOldWorkout() throws {
        let g = try Gym(); g.phone.start(); g.sixUntil(.facePull)
        g.sixHurt(.elsewhere, .afterwards, ref: SetRef(.legCurl, 3)); g.sixRest(); g.phone.finish()
        let id = g.phone.log.workouts[0].id
        for n in 1...3 { _ = g.phone.correct(id, .legCurl, n, weight: 80, reps: 9, repsLeft: 1, note: "") }
        #expect(g.phone.nextWeight(.legCurl, .legCurl)!.weight! < 80)
    }
    // A skipped squat set done after all, once the lower back hurts, is a belt squat.
    @Test func d_afterAllWithBackPain() throws {
        let g = try Gym(); g.phone.start(); g.lift(); g.lift(); g.lift()
        g.act(.phone, .skipped([SetRef(.squat, 4)], .tooTired))
        g.sixHurt(.lowerBack, .afterwards, ref: SetRef(.squat, 3))
        #expect(g.state.current?.ref.slot == .legCurl)
        g.act(.phone, .unskipped([SetRef(.squat, 4)]))
        #expect(g.state[.squat]!.exercise == .beltSquat)
        #expect(g.state.current?.ref == SetRef(.squat, 4))
    }
}
