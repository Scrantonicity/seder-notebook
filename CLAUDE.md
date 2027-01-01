# Seder Notebook — the iPad app

Native iPadOS notebook (SwiftUI + PencilKit). Hebrew, right to left.

## Layout

| Path | What |
|---|---|
| `project.yml` | The Xcode project, as XcodeGen spec. `xcodegen generate` writes `SederNotebook.xcodeproj` (not committed) |
| `App/` | The app. `Model/` storage and paper, `Views/` SwiftUI and the PencilKit host, `Export/` PDF |
| `Tests/` | Swift Testing, run on an iPad simulator |
| `ci/` | Scripts the workflows call: simulator pick, screenshots, export options |
| `.github/workflows/` | `ci.yml` (every PR), `testflight.yml` (manual or `v*` tag) |

## Commands

| | |
|---|---|
| `xcodegen generate` | regenerate the project after adding files or changing `project.yml` |
| `ci/test-local.sh` | the tests of the UIKit-free files (`Package.swift`) on a Mac without Xcode, in seconds |
| `ci/catalyst-check.sh typecheck` / `test` | every app file type-checked, and every test run, as a Mac Catalyst build (Command Line Tools only). CI on an iPad simulator stays the gate |
| `gh workflow run CI --ref <branch>` | build + test + screenshots on GitHub |
| `gh run download <run-id> -n screenshots` | the screenshots of the running app |
| `git tag vX.Y.Z && git push origin vX.Y.Z` | a TestFlight build |

## Invariants — each has a test; never weaken the test to pass

- **A stroke the student wrote is never lost by the app.** Saves are atomic; a corrupt index is set aside, not overwritten; delete moves to the trash. `Tests/NotebookStoreTests.swift`.
- **A change to stored files reads the old format.** Testers keep their notebooks across builds; there is no data rollback.
- **No secrets in the repo.** Apple keys live in GitHub secrets only (`.gitignore` blocks `*.p8`, `*.p12`, profiles). Never print them in a workflow.
- **Hebrew RTL everywhere**, whatever language the iPad is set to (`SederNotebookApp`). Every student-facing line is plain, short Hebrew.

## Every feature, two ways

Think of each feature both as a standalone app and as one that connects to the Seder platform.

- **Alone:** it works with no platform account. Writing, import, export and backup never ask for one. What does need an account or a network says so on the screen.
- **Connected:** it uses an ability the platform already has, and does not build a second one here. Platform code stays in `App/Connect/`.
- Disconnecting, or a build with no platform address, loses no notebook and leaves no dead button.

## How work flows

- `main` takes changes by pull request only: squash merge, CI green. Branches: `nb/<topic>`.
  `.githooks/pre-push` refuses a push to main (once per clone: `git config core.hooksPath .githooks`).
- Commit messages: `area: what changed` (e.g. `canvas: save on page switch`). One step per commit.
- Look at it before calling UI done: open the CI screenshots, and for writing or zoom, a TestFlight build on a real iPad.
- This repository is public. Product plans, research, names of people and anything about testers stay out of it, in code, comments, commit messages and pull requests alike.
