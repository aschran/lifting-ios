# Working in this repo

**This repo is public.** Never put personal information in it: names, workout logs, body or health data, or personal reasons behind a rule. That covers code, test data, commit messages, branches, pull requests, build logs and screenshots. Use invented test data, and read the whole diff before every push.

[PROGRAM.md](PROGRAM.md) is the source of truth for training rules. If the code and the program disagree, stop and ask which is right. Personal weights and settings never go in this repo.

## Building

- There is usually no Mac available. GitHub Actions does all builds, and pull requests run `CI`.
- Edit `project.yml`, never an `.xcodeproj`. Minimum OS versions are set there, and `Packages/Progression/Package.swift` must match.
- See the screens by opening the `screenshots` artifact on a CI run.
- `scripts/screenshots.sh` runs one simulator at a time on purpose. Booting two during a build hung the build machine until the job timed out. The simulator step normally takes about 9 minutes.
- "The job was not acquired by Runner" means GitHub had no free Mac, not that the code failed. Run it again.
- Every push to `main` that changes more than Markdown uploads a TestFlight build. The workflow can also be started by hand. TestFlight builds expire after 90 days.

## Signing

- Secrets are used only in `testflight.yml`, which runs only on `main`. Never use them in a pull request job, and never use `pull_request_target`.
- `scripts/release.sh` archives unsigned and signs at export with Apple's cloud-managed certificate, so no development certificates are created. Keep it that way: automatic signing at the archive step creates a certificate on every run.
- Signing output contains the certificate holder's name. Do not print it, and do not upload the `.ipa` or archive as an artifact.
- Pin third-party actions to a full commit ID.
- The build number is the workflow's run number and attempt. Renaming `testflight.yml` resets it, and Apple requires it to rise.
