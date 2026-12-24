import Foundation
import Testing
@testable import WorkoutCore

@MainActor private extension Gym {
    /// Exactly what the "It hurts" sheet does.
    func hurts(_ place: Pain.Place, _ response: PainResponse) {
        let line = state[state.current!.ref.slot]!, exercise = line.exercise, weight = state.weightThatHurts(line.slot)
        act(.phone, .hurt(line.slot, exercise, place, response, weight: weight))
        if response == .wentLighter { act(.phone, .changedWeight(line.slot, Finding.lighter(exercise, than: weight))) }
    }
    func until(_ s: Slot) { while state.current!.ref.slot != s { lift() } }
    func rest() { while state.current != nil { lift() } }
}
private func without(_ keys: [(Slot, Exercise)]) -> Settings { var x = invented; for (s, e) in keys { x.startingWeights[.init(s, e)] = nil }; return x }

/// What a fifth independent review found.
@MainActor @Suite struct FoundInFifthReview {
    // New exercise. Set 1 at 50 is easy but hurts. He logs it, then taps "It hurts", "Go lighter".
    @Test func a1_findingHurtAfterLoggingGoLighter() throws {
        let g = try Gym(without([(.lateralRaise, .lateralRaise)])); g.skipTo(.d); g.phone.start(); g.until(.lateralRaise)
        g.act(.phone, .changedWeight(.lateralRaise, 50)); g.lift(12, left: 4)
        g.hurts(.elsewhere, .wentLighter)
        #expect(g.state[.lateralRaise]!.weight < 50)
        g.rest(); g.phone.finish(); g.days(7); g.skipTo(.d)
        #expect(g.phone.preview[.lateralRaise]!.weight < 50)
    }
    @Test(arguments: [PainResponse.stopped, .switched]) func a2_findingHurtAfterLoggingStop(_ r: PainResponse) throws {
        let g = try Gym(without([(.lateralRaise, .lateralRaise)])); g.skipTo(.d); g.phone.start(); g.until(.lateralRaise)
        g.act(.phone, .changedWeight(.lateralRaise, 50)); g.lift(12, left: 4)
        g.hurts(.elsewhere, r)
        g.rest()
        g.phone.finish(); g.days(7); g.skipTo(.d)
        let p = g.phone.plan(for: .lateralRaise, .lateralRaise)
        #expect((p.weight ?? 0) < 50)
    }
    // Hurts during the very first set, before anything is logged; next week it climbs past the weight that hurt.
    @Test func b_nextWeekClimbsPastWhatHurt() throws {
        let g = try Gym(without([(.lateralRaise, .lateralRaise)])); g.skipTo(.d); g.phone.start(); g.until(.lateralRaise)
        g.act(.phone, .changedWeight(.lateralRaise, 50)); g.hurts(.elsewhere, .stopped); g.phone.finish()
        g.days(7); g.skipTo(.d); g.phone.start(); g.until(.lateralRaise)
        var w: [Double] = []
        while g.state.current?.ref.slot == .lateralRaise { w.append(g.state[.lateralRaise]!.weight); g.lift(12, left: 4) }
        #expect(w.max()! < 50)
    }
    // Ten weeks off. He sets bench B by hand in My weights and does it. Bench D?
    @Test func c_benchDAfterSettingBByHand() throws {
        let g = try Gym(); g.skipTo(.b); g.workout(); g.days(2); g.skipTo(.d); g.workout()
        g.days(70); g.skipTo(.b); g.phone.setWeight(140, .benchB, .bench); g.workout()
        g.days(2); g.skipTo(.d)
        #expect(g.phone.preview[.benchD]!.weight < 170)
    }
    @Test func d_twoOfThreeDuringFewerSets() throws {
        let g = try Gym(); g.workout()
        g.phone.answerFourthSets(g.phone.log.workouts[0].id, skip: true)
        g.days(3); g.skipTo(.a)
        g.phone.start(); #expect(g.state[.squat]!.normalSets == 3)
        g.lift(8); g.lift(8); g.act(.phone, .skipped([SetRef(.squat, 3)], .shortOnTime)); g.rest(); g.phone.finish()
        let p = g.phone.plan(for: .squat, .squat)
        #expect(!p.reason.contains("didn't count"))
    }
    // Bench hurts with no pain-free weight, months after the last chest press: both days use it.
    @Test func e_chestPressOnDAfterMonths() throws {
        let g = try Gym()
        // Busy bench once on each day, then three months of normal bench.
        for l in [Letter.b, .d] { g.skipTo(l); g.phone.start(); g.act(.phone, .replaced(l == .b ? .benchB : .benchD)); g.rest(); g.phone.finish(); g.days(2) }
        for _ in 0..<12 { for l in [Letter.b, .d] { g.skipTo(l); g.workout { s, n in s == .benchB || s == .benchD ? 7 : nil }; g.days(3) } }
        g.skipTo(.b); g.phone.start(); g.lift(8); g.hurts(.elsewhere, .switched)
        while g.state.current?.ref.slot == .benchB { g.lift(7, left: 2) }
        g.rest(); g.act(.phone, .answeredPain(.benchB, .bench, .none)); g.phone.finish()
        g.days(2); g.skipTo(.d)
        let p = g.phone.preview[.benchD]!
        #expect(p.weight < 145)
    }
    // Belt squats after months: set 1 at 140 hurts and is logged as easy. "Go lighter" offers a heavier weight.
    @Test func a3_goLighterOffersMore() throws {
        var s = invented; s.startingWeights[.init(.crunch, .crunch)] = nil
        let g = try Gym(s); g.skipTo(.c); g.phone.start(); g.until(.crunch)
        g.act(.phone, .changedWeight(.crunch, 140)); g.lift(15, left: 4)
        g.hurts(.elsewhere, .wentLighter)
        #expect(g.state[.crunch]!.weight < 140)
    }
    // Same mistake without finding: he raised the weight for the next set, then says the last one hurt.
    @Test func a4_raisedThenHurt() throws {
        let g = try Gym(); g.skipTo(.c); g.phone.start(); g.lift(15, left: 3)
        g.act(.phone, .changedWeight(.legExtension, 110)); g.hurts(.elsewhere, .stopped); g.rest(); g.phone.finish(); g.days(7)
        #expect(g.phone.plan(for: .legExtension, .legExtension).weight! < 100)
    }
    // Every set of the first workout was far too easy, and the app said "Try 35".
    @Test func h_stopsFindingAtAnEasyWeight() throws {
        let g = try Gym(without([(.triceps, .triceps)])); var firsts: [Double] = []
        for _ in 0..<6 { g.skipTo(.b); g.phone.start()
            while let c = g.state.current { if c.ref.slot == .triceps { if c.ref.number == 1 { firsts.append(g.state[.triceps]!.weight) }; g.lift(15, left: 4) } else { g.lift(9, left: 2) } }
            g.phone.finish(); g.days(7) }
        #expect(firsts[1] >= 35)
    }

    // The last bench set hurts. By then "It hurts" is about the row, so it is reported on the set.
    @Test func painInTheLastSetCounts() throws {
        let g = try Gym(); g.skipTo(.b); g.workout(); g.days(7); g.skipTo(.b); g.phone.start(); g.until(.row)
        let set = SetRef(.benchB, 4)
        #expect(!g.state.canStillChange(set))
        g.act(.phone, .hurt(.benchB, .bench, .elsewhere, .afterwards, weight: g.state.set(set)!.performance!.weight))
        #expect(g.state.current?.ref.slot == .row)
        #expect(g.state.lastResolved == set)
        g.rest()
        #expect(g.phone.session!.questions(now: g.time).isEmpty)
        g.phone.finish()
        #expect(g.phone.plan(for: .benchB, .bench).weight! < 185)
        #expect(g.phone.plan(for: .benchD, .bench).weight! <= 170)
    }

    // Also on the end screen. The bonus set of the same exercise is no longer offered.
    @Test func painReportedAtTheEnd() throws {
        let g = try Gym(); g.skipTo(.d); g.phone.start(); while g.state.phase != .ended { g.lift() }
        #expect(g.state.bonusOffer != nil)
        g.act(.phone, .hurt(.lateralRaise, .lateralRaise, .elsewhere, .afterwards, weight: 40))
        #expect(g.state.bonusOffer == nil)
        #expect(g.watch.session?.state.bonusOffer == nil)
        g.phone.finish()
        #expect(g.phone.plan(for: .lateralRaise, .lateralRaise).weight! < 40)
    }

    // Lower back pain noticed after the squats still changes what comes later that day.
    @Test func backPainAfterSquatsIsAsSquatting() throws {
        let g = try Gym(); g.phone.start(); g.until(.legCurl)
        g.act(.phone, .hurt(.squat, .squat, .lowerBack, .afterwards, weight: 225)); g.rest(); g.phone.finish()
        g.days(7); g.skipTo(.a)
        #expect(g.phone.plan.asksAboutBack)
        #expect(g.phone.preview[.squat]!.exercise == .beltSquat)
    }

    // Lower back pain in the last squat set, reported at each moment it can be noticed.
    @Test(arguments: ["next set", "next exercise", "end screen", "after the workout"])
    func backPainInTheLastSquatSet(_ moment: String) throws {
        let g = try Gym(); g.phone.start(); g.until(.legCurl)
        let set = SetRef(.squat, 4)
        func report() { g.act(.phone, .hurt(.squat, .squat, .lowerBack, .afterwards, weight: g.state.set(set)!.performance!.weight)) }
        if moment == "next set" { report() }
        g.lift()
        if moment == "next exercise" { report() }
        g.rest()
        if moment == "end screen" { report() }
        g.phone.finish()
        if moment == "after the workout" { g.phone.reportBackPain(daysAgo: 0) }
        #expect(g.phone.log.workouts[0].doneCount == 10)
        g.days(2)
        #expect(g.phone.plan.asksAboutBack)
        g.skipTo(.c)
        #expect(g.phone.preview[.hipExtension]?.exercise == .hipThrust)
        g.skipTo(.a)
        #expect(g.phone.preview[.squat]?.exercise == .beltSquat)
        // Two workouts without pain, and the four weeks if they apply: back about 25% lighter.
        for letter in [Letter.b, .d] { g.phone.backHurts = false; g.skipTo(letter); g.workout(); g.days(2) }
        g.days(28); g.skipTo(.a)
        #expect(g.phone.preview[.squat]?.exercise == .squat)
        #expect(g.phone.preview[.squat]!.weight <= 170)
    }

    // The last set of the whole workout: hip extensions moved to the end.
    @Test func backPainInTheLastSetOfTheWorkout() throws {
        let g = try Gym(); g.skipTo(.c); g.phone.start()
        g.act(.phone, .ordered(g.state.order(moving: g.state.order.first { $0.slots == [.hipExtension] }!, to: g.state.order.count - 1)))
        while g.state.phase != .ended { g.lift() }
        let last = g.state.lastLogged!
        #expect(last.slot == .hipExtension)
        g.act(.phone, .hurt(.hipExtension, .hipExtension, .lowerBack, .afterwards, weight: g.state.set(last)!.performance!.weight))
        g.phone.finish(); g.days(2)
        #expect(g.phone.plan.asksAboutBack)
        g.skipTo(.a); #expect(g.phone.preview[.squat]?.exercise == .beltSquat)
        g.skipTo(.c); #expect(g.phone.preview[.hipExtension]?.exercise == .hipThrust)
    }
}

private extension PhoneModel { func plan(for s: Slot, _ e: Exercise) -> Prescription { log.coach.plan(for: s, on: today).prescription(for: e) ?? log.coach.plan(for: s, on: today).prescription! } }
