# Lifting

A native iPhone and Apple Watch app for logging strength training. Early development: the apps are currently blank.

- [PROGRAM.md](PROGRAM.md): the training program the app follows
- `App/`, `Watch/`, `Shared/`: the SwiftUI apps
- `Packages/Progression/`: decides the next weights, with no UI code. Test it with `swift test --package-path Packages/Progression`
- `project.yml`: [XcodeGen](https://github.com/yonaskolb/XcodeGen) project definition. Run `scripts/generate-project.sh` on a Mac to create `Lifting.xcodeproj`.
- `.github/workflows/ci.yml`: tests on Linux, then builds and takes simulator screenshots on a Mac when needed, without secrets
- `.github/workflows/testflight.yml`: signs `main` and uploads it to TestFlight
- `.github/workflows/retry.yml`: starts a job again when no Mac was free

All rights reserved.
