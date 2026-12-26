import Foundation
import Testing
@testable import WorkoutCore

@MainActor @Suite struct PopUps {
    @Test func aWholeSetFromThePopUp() throws {
        let gym = try Gym()
        #expect(gym.phone.popUp == nil)
        gym.skipTo(.b)
        gym.phone.start()
        #expect(gym.phone.popUp?.title == "Bench 185, set 1")
        #expect(gym.phone.popUp?.mode == .ready)
        gym.wait(2)
        gym.phone.startSet(timed: true)
        #expect(gym.phone.popUp?.reps == 8)
        gym.wait(40)
        gym.phone.changePopUpReps(by: -1)
        #expect(gym.phone.popUp?.reps == 7)
        gym.phone.log(repsLeft: 2)
        let end = gym.state.lastEnd!
        #expect(gym.phone.popUp?.mode == .resting(start: end, end: end + 150, isLocked: true))
        #expect(gym.phone.popUp?.saved == "7 reps · 2 RIR")
        // Start does nothing yet.
        gym.wait(5)
        gym.phone.startSet(timed: true)
        #expect(gym.state.running == nil)
        gym.phone.startFixInPopUp()
        #expect(gym.phone.popUp?.mode == .fixing(restEnd: end + 150))
        gym.phone.changePopUpReps(by: -1)
        gym.phone.fixInPopUp(repsLeft: 1)
        #expect(gym.state.set(SetRef(.benchB, 1))?.performance?.reps == 6)
        #expect(gym.state.set(SetRef(.benchB, 1))?.performance?.end == end)
        gym.wait(11)
        #expect(gym.phone.popUp?.mode == .resting(start: end, end: end + 150, isLocked: false))
        gym.phone.startSet(timed: true)
        #expect(gym.phone.popUp?.reps == 6)
    }

    @Test func tapsRightAfterAChangeAreIgnored() throws {
        let gym = try Gym()
        gym.phone.start()
        gym.lift()
        #expect(!gym.phone.allowsTap())
        #expect(!gym.watch.allowsTap())
        gym.wait(0.45)
        #expect(gym.phone.allowsTap())
        guard case .rest(let rest) = gym.state.phase else { return }
        for change in [rest.lockedUntil, rest.end] {
            gym.time = change + 0.2
            #expect(!gym.phone.allowsTap())
            gym.time = change + 0.45
            #expect(gym.phone.allowsTap())
        }
    }

    /// Start lights up 15 seconds after a set. That doesn't change "Fix last set", so it mustn't swallow a fix.
    @Test func aFixIsSavedWhileStartLightsUp() throws {
        let gym = try Gym()
        gym.phone.start()
        let ref = gym.lift(8)
        guard case .rest(let rest) = gym.state.phase else { return }
        for change in [rest.lockedUntil, rest.end] {
            gym.time = change - 3
            gym.phone.startFixInPopUp()
            #expect(!gym.phone.allowsTapInPopUp() && !gym.phone.allowsTap())
            gym.time = change + 0.2
            #expect(gym.phone.allowsTapInPopUp())
            #expect(gym.watch.allowsTap(isFixing: true))
            #expect(!gym.phone.allowsTap() && !gym.watch.allowsTap())
            gym.phone.fixInPopUp(repsLeft: 1)
            #expect(gym.state.set(ref)?.performance?.repsLeft == 1)
            #expect(!gym.phone.allowsTapInPopUp())
        }
    }

    /// The system doesn't redraw the pop-up at zero, so it has to be told.
    @Test func thePopUpKnowsThatRestIsOver() throws {
        let gym = try Gym()
        gym.phone.start()
        gym.lift()
        guard case .rest(let rest) = gym.state.phase else { return }
        gym.time = rest.end - 5
        let before = gym.phone.popUp
        #expect(before?.isOver == nil)
        gym.time = rest.end
        #expect(gym.phone.popUp?.isOver == true && gym.phone.popUp != before)
        gym.lift()
        #expect(gym.phone.popUp?.isOver == nil)
        // One saved by an older version can still be read.
        let old = try JSONEncoder().encode(before)
        #expect(try JSONDecoder().decode(PopUp.self, from: old) == before)
    }

    @Test func progressInWords() throws {
        let gym = try Gym()
        #expect(ProgressSummary(gym.phone.log, .squat) == nil)
        gym.workout()
        #expect(ProgressSummary(gym.phone.log, .squat)?.words == "One workout so far")
        gym.days(28)
        gym.phone.setWeight(240, .squat, .squat)
        gym.skipTo(.a)
        gym.workout()
        #expect(ProgressSummary(gym.phone.log, .squat)?.words == "Up 15 lb in 4 weeks")
        #expect(ProgressSummary.title(.benchD) == "Bench, workout D")
    }

    @Test func namesFitTheWatch() {
        for exercise in Exercise.allCases { #expect(exercise.shortTitle.count <= 11) }
    }
}
