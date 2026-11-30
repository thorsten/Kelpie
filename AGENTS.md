# Instructions for coding agents

Kelpie is two native apps (macOS menu bar; iPadOS and iOS) that start and stop the Herdr
spaces of a Mac from an iPad or iPhone over USB. The second app is called the iPad app
throughout (target `KelpiePad`); it runs on the iPhone as well. Read `docs/SPEC.md` before changing behavior and
`docs/findings.md` before assuming anything about `hc` or usbmuxd.

## Rules that protect the user's machine

The development Mac runs real Herdr spaces with live agents.

- Read-only `hc` commands (`ls`, `get`, `schema`, `events`, `--help`, `--skill`, `read`)
  are fine at any time.
- Anything that changes state (`hc send`, `interrupt`, `keys`): only in the space
  `Voltopia`, and only after asking the user.
- Never run `hc kill` or `hc rm`. Never add them to `HcClient`.
- If you run `hc send` from inside a Herdr terminal, unset `HC_TERMINAL_ID` first
  (`env -u HC_TERMINAL_ID hc send …`). Otherwise hc wraps the text in `<hc from="…">`.
- Do not guess. If `hc` or usbmuxd behaves differently from `docs/SPEC.md`, stop and
  report it; then record the fact in `docs/findings.md` and fix the specification.

## Build and test

```bash
xcodegen generate                      # after changing project.yml or adding app files
swift test --package-path KelpieKit    # fast, covers all logic
xcodebuild -scheme KelpieMac -destination 'platform=macOS' -derivedDataPath .build/DerivedData build test
xcodebuild -scheme KelpiePad -destination 'generic/platform=iOS' -derivedDataPath .build/DerivedData CODE_SIGNING_ALLOWED=NO build
python3 Scripts/check-site.py site     # after changing site/
# The iPad and iPhone app's user interface, in a simulator; after changing KelpiePad/ (about 2 minutes):
xcodebuild -scheme KelpiePad -destination 'platform=iOS Simulator,name=<an iPhone or iPad>' -derivedDataPath .build/DerivedData test
```

Run them after every step. `Kelpie.xcodeproj` is generated and not checked in.

For screenshots without real project names, a Debug build has a demo mode with invented
spaces instead of the real `hc` (`KelpieMac/Demo.swift`):
`open -n --env KELPIE_DEMO=1 Kelpie.app --args -language en`. It connects to no iPad.
With `--env KELPIE_DEMO_HOOK=1` as well, the menu shows the note of a failed hook; with
`--env KELPIE_DEMO_HC_VERSION=0.2.0` the note for an `hc` version that was not checked;
with `--env KELPIE_DEMO_UPDATE=9.0.0` the note that a newer Kelpie was released.
When Kelpie has been checked against a new `hc`, add the version to `HcVersion.tested`.

GitHub Actions runs the same on every push to `main` and on pull requests, the UI tests
in a second job
(`.github/workflows/ci.yml`, runner image `xcode-27`). It builds without signing and
publishes nothing; releases of the Mac app are made locally with
`Scripts/release-mac.sh`.
Dependabot proposes newer versions of the actions the workflows use, once a month in one
pull request (`.github/dependabot.yml`).

The website in `site/` is handwritten HTML with one stylesheet and one script. Unlike the
apps it is in English only. A push to `main` that touches `site/` publishes it on GitHub
Pages (`.github/workflows/pages.yml`).

## Code conventions

- Swift 6 language mode with strict concurrency. No third-party packages.
- Logic lives in the package `KelpieKit` (targets `KelpieKit`, `KelpieMacCore`,
  `KelpiePadCore`); the app targets `KelpieMac` and `KelpiePad` hold only user interface.
- Space logic is written against the protocol `HcClient` and tested with `FakeHcClient`.
  Tests never call the real `hc` and never open `/var/run/usbmuxd`
  (`FakeUsbmuxd` in the tests stands in for it).
- External programs are started with `Process` and an argument array, never a shell
  line. The only exception is the hooks from `spaces.json`, which are shell commands by
  definition.
- Tests use Swift Testing (`import Testing`). The one exception is `KelpiePadUITests`,
  which drives the app in a simulator and needs XCTest for that. There a step that must
  not fail throws; `continueAfterFailure = false` deadlocks an async test.
- User-visible text exists in German and English, side by side at the place of use:
  `language.pick("Deutsch", "English")`. Never add a text in one language only.
  The one exception to "at the place of use" are the names of the Shortcuts actions
  (`KelpieMac/SpaceIntents.swift`): the system reads them at build time, so their
  German lives in `KelpieMac/de.lproj/`, with the English text as the key. Words
  shared by both apps live in `KelpieKit` (`SpaceWording.swift`). Code, comments,
  messages on the wire and documentation are English.
- Personal signing values go in `Config/Local.xcconfig`, which stays out of git.
- XcodeGen writes the Info.plists and entitlements of the Mac app and its widget into
  `Config/Generated/` from `project.yml`; they are not checked in either.
- The widget (`KelpieWidget/`) only reads `BoardSnapshot` from the shared container.
  Its views in `BoardView.swift` use no WidgetKit, so they can be drawn outside of it.
- Every build is stamped with its git commit (`Scripts/stamp-commit.sh`, key
  `KelpieCommit` in the built Info.plist). Both apps show it next to the version; a `+`
  means the build came from uncommitted changes. Commit before building a release.

## Commits

- One commit per finished step, with a message that says what the step delivers.
- Do not add a `Co-Authored-By` line or any other tool attribution to commit messages.
