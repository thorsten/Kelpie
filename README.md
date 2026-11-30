# Kelpie

[![CI](https://github.com/thorsten/Kelpie/actions/workflows/ci.yml/badge.svg)](https://github.com/thorsten/Kelpie/actions/workflows/ci.yml)

Two native apps that let an iPad or iPhone start and stop the Herdr spaces of a Mac over
a USB cable.

Website: <https://thorsten.github.io/Kelpie/>

The iPad or iPhone shows one button per space. The color is the state: gray for off,
green for an idle agent, orange for a working one, red for one that waits for you (a
permission, a question). A tap starts the agent in the space's first free shell tab, or
shuts it down cleanly with `/exit`. The Mac app sits in the menu bar and does the same
on its own.

The connection runs over the USB cable only (usbmux). Nothing listens on the network.
The Mac app sends no request to the network either, unless you switch on its daily
check for a new version in the settings.

![The iPad app: one button per space, colored by state](docs/images/ipad.png)

*The board on an iPad with example spaces, what needs you first: red needs you, orange
is working, green ready, gray off.*

<img src="docs/images/iphone.png" alt="The same app on an iPhone: the spaces in one column" width="260">

*The same app on an iPhone held upright: one column of wide buttons.*

<img src="docs/images/mac.png" alt="The Mac app's menu: every space with its state" width="460">

*The Mac app in the menu bar, with the same example spaces: a click toggles a space.*

<img src="docs/images/widget.png" alt="The Mac app's widget in three sizes" width="620">

*The Mac app's widget for the desktop, in its three sizes.*

## What it does

On the iPad or iPhone:

- **A button per space.** Under the name the agent says in a few words what it is
  doing; a bar shows its progress if it reports one, and next to the state stands for
  how long the space has been in it. A symbol of your choice helps to find a space by
  its shape.
- **A tap starts or stops.** An orange or red button asks first, because the agent is
  interrupted before it is stopped; a working agent can also be interrupted and left
  running.
- **A long press offers more:** restart the space, start it with another agent, run
  one of your own actions, or list every agent of a space that has several.
- **It tells you when you are needed.** The button pulses, and a short tone plays if
  you switch it on.
- **It stays out of the way.** The screen can dim when nothing happens, or between two
  hours of the day.
- An iPad and an iPhone on the same Mac show the same board side by side.

On the Mac:

- **The menu** lists every space with its state; a click toggles it. It also restarts a
  space, starts it with another agent, runs actions and stops all ready spaces at once.
  The icon in the menu bar shows whether a space needs you or works.
- **Notifications** when a space starts to need you, and if you like when an agent
  finishes, each with a button that stops the space. Quiet hours silence them.
- **Shortcuts.** One key press opens the menu from any app; a space can have a key
  press of its own that toggles it.
- **A widget** for the desktop in three sizes: how many spaces need you, work and are
  ready, and from the medium size on the list, each space with a button that starts or
  stops it.
- **Actions for the Shortcuts app:** "Start Space", "Stop Space" and "Find Spaces", for
  example those that need you. "Stop Space" only stops a space that is ready.
- **Agents that are only ready can be stopped** after a number of hours. Off unless you
  set it; an agent that works or waits for you is never stopped.

Both apps are in German and English. The language is chosen in the Mac app's settings
and applies to the iPad or iPhone as well; without a choice Kelpie follows the system
language.

## Requirements

- macOS 14 or later with the Herdr app and its command line tool `hc`
- An iPad with iPadOS 17 or later, or an iPhone with iOS 17 or later. The Mac app also
  works without either.
- To build the app for iPad and iPhone: Xcode with Swift 6, an Apple developer account,
  and [XcodeGen](https://github.com/yonaskolb/XcodeGen) to generate the project file (a
  build-time tool; the apps have no third-party dependencies)

## Install

**The Mac app** is on the [releases page](https://github.com/thorsten/Kelpie/releases)
as a signed and notarized zip: unpack it, move `Kelpie.app` to `/Applications`, start
it.

**The app for iPad and iPhone** has no download. An app outside the App Store runs only
on devices registered with the developer account that signed it, so you build and
install it yourself:

1. Copy `Config/Local.xcconfig.example` to `Config/Local.xcconfig` and enter your Apple
   team ID and a bundle ID prefix. That file is not checked in.
2. Switch on Developer Mode on the device (Settings, Privacy & Security; the entry
   appears once the device was attached to a Mac with Xcode).
3. Build and install. `xcrun devicectl list devices` shows the UDID; the first build
   registers the device in your developer account.

```bash
xcodegen generate
xcodebuild -scheme KelpiePad -destination 'platform=iOS,id=<UDID>' \
  -allowProvisioningUpdates -allowProvisioningDeviceRegistration build
xcrun devicectl device install app --device <UDID> <path to Kelpie.app>
```

The app is signed with a development profile, which expires. The app warns before that
and shows the date in its "…" menu; then build and install it again.

## Get started

1. Start Kelpie on the Mac. It lives in the menu bar; the menu lists every space, a
   click toggles it. On first launch it looks for `hc` in your login shell's `PATH`;
   the path can be changed in the settings, where "Launch at login" is as well.
2. Start Kelpie on the iPad or iPhone and plug it into the Mac. Within a few seconds
   both sides show the connection, and the device shows one button per space.
3. Tap a gray button to start the agent, a green one to stop it.

The widget is added like any other: right-click the desktop, "Edit Widgets", "Kelpie".

Both apps have to speak the same protocol version. After an update that changes it,
update the Mac app and the app on the device together; until then both show a notice
and toggle nothing. Which build is running is shown at the bottom of the Mac app's
settings and in the "…" menu on the device, as version and git commit, for example
`Kelpie 0.13.0 (6836dda)`.

## Configuration

Kelpie works without any configuration: every space in `hc ls` appears, and a tap
starts `sandbox run claude` unless you set another agent command in the Mac app's
settings. Everything per space is set in the tab "Spaces" of those settings. It writes
the optional file `~/.config/kelpie/spaces.json`, which you can also edit by hand:

```json
{
  "defaults": { "agent": "sandbox run claude", "stopIdleAfterHours": 8 },
  "website": {
    "up": "docker compose up -d",
    "down": "docker compose down",
    "actions": [ { "name": "Tests", "run": "npm test" } ]
  },
  "docs.example.org": { "agent": "none" }
}
```

An entry is named after its space; `defaults` applies to every space that does not say
otherwise.

| Key | What it does |
|---|---|
| `agent` | The command typed into the shell to start the agent; `none` for a space without one. |
| `agents` | Further agent commands with a name, for example `[ { "name": "Codex", "run": "sandbox run codex" } ]`. A tap still starts `agent`; a space that is off can be started with one of these instead, from the Mac menu ("Start with") or with a long press on its button. |
| `up` / `down` | Hooks run through `/bin/zsh -lc` in the space's folder before the agent starts and after it has stopped. A hook that fails stops the toggle, and the Mac menu shows what it printed. |
| `actions` | Named commands of your own, for example `[ { "name": "Tests", "run": "npm test" } ]`. They run like hooks in the space's folder, whatever the agent does, from the Mac menu ("Actions") or with a long press on the space's button. With `"tab": true` the command is typed into a free shell tab of the space instead, where you see it run; Kelpie then does not learn how it ends. |
| `stopIdleAfterHours` | After this many hours of being only ready, the space's agents are stopped. `0` in a space's entry exempts it from `defaults`. |
| `notifyFinished` | `true` or `false` decides for this space whether the Mac notifies when its agent finishes; without it the switch in the settings applies. |
| `icon` | The name of an SF Symbol, such as `globe`, shown on the space's button. |
| `pinned` / `order` | `"pinned": true` keeps a space at the front, whatever its state; `"order": 1` gives it a place among the others (lower numbers first, spaces without a number follow by name). |
| `shortcut` | A key press that toggles the space from any app on the Mac. Record it in the settings; the file then holds something like `{"key": "K", "keyCode": 40, "modifiers": 3}`. |
| `hidden` | `true` keeps a space out of the Mac menu, off the board and out of the widget. |

`agents` and `actions` in `defaults` are offered for every space. `icon`, `pinned`,
`order`, `shortcut` and `hidden` only count in a space's own entry.

Active spaces are listed first (needs you, working, ready), the ones that are off
below; "Show active spaces first" in the Mac app's settings turns that off.

## How it stays safe

- Kelpie types only what is configured on the Mac: an agent command, `/exit`, or an
  action marked `"tab": true`. The iPad or iPhone sends names, never commands; text
  from it never reaches a shell.
- It interrupts an agent only when you asked for that, and never forces a send into a
  program that waits for an answer.
- It never calls `hc kill` or `hc rm`; the shell tabs of a space stay.
- It toggles only spaces that are in the current `hc ls`.
- The app on the device listens on loopback only, and the widget on the Mac runs in
  the sandbox and reads one file.

## Development

```bash
xcodegen generate
swift test --package-path KelpieKit
xcodebuild -scheme KelpieMac -destination 'platform=macOS' build test
xcodebuild -scheme KelpiePad -destination 'generic/platform=iOS' build
```

Without `Config/Local.xcconfig` the Mac app is signed to run locally; its widget then
has no container to share with the app and stays empty.

The board's user interface has tests of its own, which drive the app in a simulator:

```bash
xcodebuild -scheme KelpiePad -destination 'platform=iOS Simulator,name=<an iPhone or iPad>' test
```

To try both apps without a device, run `KelpiePad` in an iPad or iPhone simulator and
switch on "Also connect to the simulator" in the Mac app's settings.

For a Mac other than the one you build on, the app has to be signed with a Developer ID
and notarized, or Gatekeeper refuses it:

```bash
xcrun notarytool store-credentials kelpie-notary --apple-id <apple id> --team-id <team id>
Scripts/release-mac.sh        # writes .build/dist/Kelpie-<version>.zip
```

| Path | Contents |
|---|---|
| `KelpieKit/` | Swift package with all logic and all tests |
| `KelpieKit/Sources/KelpieKit` | shared: `hc ls` parser, space model, protocol, framing, configuration |
| `KelpieKit/Sources/KelpieMacCore` | Mac: `HcClient`, `SpaceController`, status source, `DeckLink`, usbmux client |
| `KelpieKit/Sources/KelpiePadCore` | iPad and iPhone: loopback listener, `DeckModel` |
| `KelpieMac/` | menu bar app (user interface only) |
| `KelpieWidget/` | the Mac app's desktop widget |
| `KelpiePad/` | the app for iPad and iPhone (user interface only) |
| `KelpiePadUITests/` | UI tests of that app, run in a simulator |
| `Scripts/make-icons.swift` | draws the app icons |
| `Scripts/stamp-commit.sh` | build phase: writes the git commit into each app |
| `Scripts/release-mac.sh` | builds, signs and notarizes the Mac app for another Mac |
| `Scripts/check-site.py` | checks the website before it is published |
| `site/` | the website (static HTML, published on GitHub Pages) |
| `docs/SPEC.md` | the specification: what Kelpie does, in full |
| `docs/findings.md` | what was verified on a real machine, and how |
| `docs/IDEAS.md` | what Kelpie could still grow into, and what was decided against |
| `docs/prototype/` | the three scripts the apps replace |
| `CHANGELOG.md` | what changed in each version |
| `AGENTS.md` | rules for coding agents that work on Kelpie |

## Status

Working. The acceptance checks of `docs/SPEC.md` section 8 passed on an iPad mini, and
the notarized Mac app runs on a second Mac. The features up to 0.13.0 were tried on the
real devices; `docs/findings.md` says which, and names the few that were only covered
by tests.

## How it was built

Kelpie was built with the help of [Claude Code](https://claude.com/claude-code).

## License

Copyright © 2026 Thorsten Rinne.

Released under the MIT License, see [LICENSE](LICENSE).
