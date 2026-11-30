# Kelpie

[![CI](https://github.com/thorsten/Kelpie/actions/workflows/ci.yml/badge.svg)](https://github.com/thorsten/Kelpie/actions/workflows/ci.yml)

Two native apps that let an iPad or iPhone start and stop the Herdr spaces of a Mac over
a USB cable.

Website: <https://thorsten.github.io/Kelpie/>

The iPad or iPhone shows one button per space. The color is the state: gray for off, green for an
idle agent, orange for a working one, red for one that waits for you (a permission, a
question). A symbol of your choice per space helps to find it by shape. Under the name
the agent says in a few words what it is doing, a bar shows
its progress if it reports one, and next to the state stands for how long the space has
been in it. When a space
starts to need you, the Mac shows a notification and the button pulses. A tap starts the agent in the space's first free
shell tab, or shuts it down cleanly with `/exit`. The Mac app sits in the menu bar and
does the same on its own.

The connection runs over the USB cable only (usbmux). Nothing listens on the network.
The Mac app sends no request to the network either, unless you switch on its daily
check for a new version in the settings.

![The iPad app: one button per space, colored by state](docs/images/ipad.png)

*The iPad app with example spaces, what needs you first: red needs you, orange is working,
green ready, gray off.*

<img src="docs/images/iphone.png" alt="The same app on an iPhone: the spaces in one column" width="260">

*The same app on an iPhone held upright: one column of wide buttons.*

<img src="docs/images/mac.png" alt="The Mac app's menu: every space with its state" width="460">

*The Mac app in the menu bar, with the same example spaces: a click toggles a space.*

<img src="docs/images/widget.png" alt="The Mac app's widget in three sizes" width="620">

*The Mac app's widget for the desktop, in its three sizes.*

**Status:** working. The six acceptance checks of `docs/SPEC.md` section 8 passed on an
iPad mini, and the notarized Mac app runs on a second Mac. The iPhone was tried on one
real device. All open points in section 9
of the specification are answered.

## Download

The Mac app is on the [releases page](https://github.com/thorsten/Kelpie/releases) as a
signed and notarized zip: unpack it, move `Kelpie.app` to `/Applications`, start it.

There is no download for the app for iPad and iPhone. An app outside the App Store runs only on
devices registered with the developer account that signed it, so you build and install
it yourself with your own Apple developer account; see [Build](#build).

## Requirements

- macOS 14 or later with the Herdr app and its command line tool `hc`
- iPadOS 17 or later, or an iPhone with iOS 17 or later (one column of buttons when
  held upright; both can be on the cable at the same time)
- For building: Xcode with Swift 6, and [XcodeGen](https://github.com/yonaskolb/XcodeGen) to generate
  the project file (a build-time tool; the apps have no third-party dependencies)

## Build

```bash
xcodegen generate
swift test --package-path KelpieKit
xcodebuild -scheme KelpieMac -destination 'platform=macOS' build test
xcodebuild -scheme KelpiePad -destination 'generic/platform=iOS' build
```

Without further setup the Mac app is signed to run locally. For a device build, copy
`Config/Local.xcconfig.example` to `Config/Local.xcconfig` and enter your Apple team ID
and a bundle ID prefix. That file is not checked in.

Install on an iPad or iPhone that has Developer Mode switched on (Settings, Privacy &
Security; the entry appears once the device was attached to a Mac with Xcode):

```bash
xcodebuild -scheme KelpiePad -destination 'platform=iOS,id=<UDID>' \
  -allowProvisioningUpdates -allowProvisioningDeviceRegistration build
xcrun devicectl device install app --device <UDID> <path to Kelpie.app>
```

`xcrun devicectl list devices` shows the UDID. The first build registers the device in
your developer account.

## Use

1. Start Kelpie on the Mac. It lives in the menu bar; the menu lists every space, a click
   toggles it. On first launch it looks for `hc` in your login shell's `PATH`; the path
   can be changed in the settings, where "Bei der Anmeldung starten" is as well.
2. Start Kelpie on the iPad or iPhone and plug it into the Mac. Within a few seconds
   both sides show the connection, and the device shows one button per space. An iPad
   and an iPhone on the same Mac show the same board side by side.
3. Tap a gray button to start the agent, a green one to stop it. An orange or red one
   asks first, because the agent is interrupted before it is stopped.

The apps are in German and English. The language is chosen in the Mac app's settings
and applies to the iPad or iPhone as well; without a choice Kelpie follows the system language.

Which build is running is shown at the bottom of the Mac app's settings and in the iPad
app's menu, as version and git commit, for example `Kelpie 0.1.0 (998acc4)`.

Both apps have to speak the same protocol version; after an update that changes it,
update the Mac app and the iPad app together. Until then both show a notice and toggle
nothing.

For a Mac other than the one you build on, the app has to be signed with a Developer ID
and notarized, or Gatekeeper refuses it:

```bash
xcrun notarytool store-credentials kelpie-notary --apple-id <apple id> --team-id <team id>
Scripts/release-mac.sh        # writes .build/dist/Kelpie-<version>.zip
```

To try both apps without a device, run `KelpiePad` in an iPad or iPhone simulator and
switch on "Auch den Simulator verbinden" in the Mac app's settings.

## Layout

| Path | Contents |
|---|---|
| `KelpieKit/` | Swift package with all logic and all tests |
| `KelpieKit/Sources/KelpieKit` | shared: `hc ls` parser, space model, protocol, framing, configuration |
| `KelpieKit/Sources/KelpieMacCore` | Mac: `HcClient`, `SpaceController`, status source, `DeckLink`, usbmux client |
| `KelpieKit/Sources/KelpiePadCore` | iPad: loopback listener, `DeckModel` |
| `KelpieMac/` | menu bar app (user interface only) |
| `KelpieWidget/` | the Mac app's desktop widget |
| `KelpiePad/` | the app for iPad and iPhone (user interface only) |
| `KelpiePadUITests/` | UI tests of that app, run in a simulator |
| `Scripts/make-icons.swift` | draws the app icons |
| `Scripts/stamp-commit.sh` | build phase: writes the git commit into each app |
| `Scripts/release-mac.sh` | builds, signs and notarizes the Mac app for another Mac |
| `Scripts/check-site.py` | checks the website before it is published |
| `site/` | the website (static HTML, published on GitHub Pages) |
| `docs/SPEC.md` | the specification |
| `docs/findings.md` | what was verified on a real machine, and how |
| `docs/prototype/` | the three scripts the apps replace |

## Configuration

Per space you can set the agent command and two hooks. The easiest way is the tab
"Spaces" in the Mac app's settings. It writes the optional file
`~/.config/kelpie/spaces.json`, which you can also edit by hand:

```json
{
  "defaults": { "agent": "sandbox run claude" },
  "prospektor": { "up": "docker compose up -d", "down": "docker compose down" },
  "download.phpmyfaq.de": { "agent": "none" }
}
```

- `agent`: the command typed into the shell to start the agent; `none` for a space
  without one.
- `up` / `down`: hooks run through `/bin/zsh -lc` in the space's folder before the agent
  starts and after it has stopped.
- `hidden`: `true` keeps a space out of the Mac menu and off the iPad.
- `notifyFinished`: `true` or `false` decides for this space whether the Mac notifies
  when its agent finishes; without it the switch in the settings applies.
- `pinned` / `order`: `"pinned": true` keeps a space at the front, whatever its state;
  `"order": 1` gives it a place among the others (lower numbers first, spaces without a
  number follow by name).
- `shortcut`: a key press that toggles the space from any app on the Mac, like a click
  on it in the menu. Record it in the settings under "Spaces"; the file then holds
  something like `"shortcut": {"key": "K", "keyCode": 40, "modifiers": 3}`.
- `stopIdleAfterHours`: after this many hours of being only ready, a space's agents
  are stopped, for example `"stopIdleAfterHours": 4` in `defaults`. An agent that works
  or waits for you is never stopped; `0` in a space's entry exempts it. Off unless set.
- `agents`: further agent commands with a name, for example
  `"agents": [ { "name": "Codex", "run": "sandbox run codex" } ]`. A tap still starts
  `agent`; a space that is off can be started with one of these instead, from the Mac
  menu ("Start with") or on the iPad or iPhone with a long press on its button. Those
  in `defaults` are offered for every space.
- `actions`: named commands of your own, for example
  `"actions": [ { "name": "Tests", "run": "composer test" } ]`. They run like hooks in
  the space's folder, whatever the agent does. You start them from the Mac menu
  ("Actions") or on the iPad with a long press on the space's button. The iPad only
  ever sends the name; the command stays on the Mac. Actions in `defaults` are offered
  for every space. With `"tab": true` the command is typed into a free shell tab of the
  space instead, where you see it run; Kelpie then does not learn how it ends.

The Mac app brings a widget for the desktop and the notification center, "Kelpie", in
three sizes: how many spaces need you, work and are ready, and from the medium size on
the list of the menu, each space with a button that starts or stops it.

The Mac app offers three actions to the Shortcuts app: "Start Space", "Stop Space" and
"Find Spaces" (for example those that need you). "Stop Space" only stops a space that is
ready, never one that works or waits for you.

The Mac's notifications can be silenced between two times of the day ("Quiet hours" in
the settings); the menu bar icon and the iPad keep showing the state.

Active spaces are listed first (needs you, working, ready), the ones that are off below;
this can be turned off in the Mac app's settings.

Spaces without an entry still appear; the list always comes from `hc ls`.

## How it stays safe

- Kelpie only ever sends the configured agent command or `/exit` to a terminal. Text from
  the iPad never reaches a shell.
- It never calls `hc kill` or `hc rm`; the shell tabs of a space stay.
- It toggles only spaces that are in the current `hc ls`.
- The iPad app listens on loopback only.

## License

Copyright © 2026 Thorsten Rinne.

Released under the MIT License, see [LICENSE](LICENSE).
