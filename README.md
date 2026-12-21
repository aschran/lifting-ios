# Lifting

A native iPhone and Apple Watch app for logging strength training. Early development: the apps are currently blank.

- `App/`, `Watch/`, `Shared/`: the SwiftUI apps
- `Packages/Progression/`: progression logic, with no UI code
- `project.yml`: [XcodeGen](https://github.com/yonaskolb/XcodeGen) project definition. Run `scripts/generate-project.sh` on a Mac to create `Lifting.xcodeproj`.
- `.github/workflows/ci.yml`: builds, tests and takes simulator screenshots, without secrets
- `.github/workflows/testflight.yml`: signs `main` and uploads it to TestFlight

All rights reserved.
