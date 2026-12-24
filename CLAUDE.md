# Working in this repo

**This repo is public.** Never put personal information in it: names, workout logs, body or health data, or personal reasons behind a rule. That covers code, test data, commit messages, branches, pull requests, build logs and screenshots. Use invented test data, and read the whole diff before every push.

[PROGRAM.md](PROGRAM.md) is the source of truth for training rules. If the code and the program disagree, stop and ask which is right. Personal weights and settings never go in this repo.

## Building

- There is usually no Mac available. GitHub Actions does all builds, and pull requests run `CI`: tests on Linux, then an app build on a Mac only when `scripts/needs-mac.sh` says the change could affect it. Keep Mac work to what Linux can't do.
- Edit `project.yml`, never an `.xcodeproj`. Minimum OS versions are set there, and `Package.swift` in both packages must match.
- GitHub drops a job when no Mac is free for about 15 minutes. `retry.yml` starts it again, for up to about two days. It only acts on runs that failed for that reason.
- `CI` doesn't run after a merge, so merge only commits that passed.
- See the screens by opening the `screenshots` artifact on a CI run. Each comes from a scene in `Shared/Demo.swift`, opened with the launch argument `-demo name`.
- A new field in anything saved to a file must be optional or have a fallback when reading. Otherwise the next version can't read what the last one saved.
- Keep logic in the packages, where Linux can test it. Screens only show it.
- On Linux, `swiftc -frontend -parse File.swift` finds syntax errors in screen code, but not type errors.
- Every push to `main` that changes more than Markdown uploads a TestFlight build. The workflow can also be started by hand. TestFlight builds expire after 90 days.

## Signing

- Secrets are used only in `testflight.yml`, which runs only on `main`. Never use them in a pull request job, and never use `pull_request_target`.
- `scripts/release.sh` archives unsigned and signs at export with Apple's cloud-managed certificate, so no development certificates are created. Keep it that way: automatic signing at the archive step creates a certificate on every run.
- Signing output contains the certificate holder's name. Do not print it, and do not upload the `.ipa` or archive as an artifact.
- Pin third-party actions to a full commit ID.
- The build number is the workflow's run number and attempt. Renaming `testflight.yml` resets it, and Apple requires it to rise.
