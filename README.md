# Lifting

A native iPhone and Apple Watch app for logging strength training.

- [PROGRAM.md](PROGRAM.md): the training program the app follows
- [FORMATS.md](FORMATS.md): the files it saves
- `App/`: the phone's screens. `Watch/`: the Watch's. `PopUp/` and `PopUpShared/`: the timer in the Dynamic Island. `Shared/`: used by phone and Watch
- `Packages/Progression/`: decides the next weights
- `Packages/WorkoutCore/`: everything else that isn't a screen: the running workout, saving, syncing the two devices, uploading
- `UITests/`: taps through the phone's screens
- `project.yml`: [XcodeGen](https://github.com/yonaskolb/XcodeGen) project definition. Run `scripts/generate-project.sh` on a Mac to create `Lifting.xcodeproj`.
- `.github/workflows/ci.yml`: tests on Linux, then builds, tests and photographs every screen on a Mac when needed, without secrets
- `.github/workflows/testflight.yml`: signs `main` and uploads it to TestFlight
- `.github/workflows/retry.yml`: starts a job again when no Mac was free

Test both packages with `scripts/test-packages.sh`. No Mac is needed.

## How a workout is kept

Every tap is an event, written to a file before it shows on screen. Each device works out the whole workout from its events, and the two only exchange events they are missing. So a dropout, a restart or the same message twice can't lose or repeat a set. See `Event.swift` and `WorkoutState.swift`.

All rights reserved.
