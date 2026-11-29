# Kelpie – Specification for Claude Code

Two native apps that let an iPad start and stop the Herdr spaces of a Mac over a USB cable.

This document is the brief for Claude Code: set up the project, build it, test it.
Section 2 contains verified facts. Section 9 lists open points that you verify on the
machine first instead of assuming them.

## 1. Goal and scope

- A button grid on the iPad: one button per Herdr space, the color shows its state,
  one tap toggles it (start the agent, or shut it down cleanly).
- Connection over the USB cable only (usbmux). The target Mac is not reachable over the
  network: no inbound access, no SSH, no Internet Sharing.
- No third-party runtime dependencies: no Homebrew, no `iproxy`, no Python, no `jq`.
- The Mac app doubles as the local control without an iPad (menu bar).

Out of scope: control over Wi-Fi/Tailscale, several Macs at once, App Store release, Android.

## 2. Verified facts (as of 2026-11-29)

### 2.1 Herdr app and `hc`

The Herdr Mac app runs on herdr-core; its CLI is `hc` (not `herdr`, which is the older
TUI). Verified with `hc` 0.1.22. Relevant commands according to `hc --help`:

| Command | Purpose |
|---|---|
| `hc ls --json` | list live terminals |
| `hc get <t>` | details of one terminal including labels |
| `hc send <t> <text>` | paste text and press enter |
| `hc interrupt <t>` | press the stop key, report what happened |
| `hc wait <t>` | wait until the program stops working |
| `hc keys <t> <keys...>` | press named keys (`esc`, `ctrl+c`, `enter`) |
| `hc kill <t>` | end the program (**do not use**, see 5.3) |
| `hc events` | follow changes live |
| `hc schema` | the API as JSON Schema |
| `hc connect` | the API over stdin/stdout |

`--json` is the default when output is piped. Errors are JSON on stderr,
`{"error":{"kind","message","hint"}}`, with exit codes 3 `not_found`, 9 `blocked`,
10 `status_mismatch`, 11 `finished`.

Behavior that the space logic depends on (details in `docs/findings.md`, point 1):

- `hc send` waits for a person's unfinished draft, up to 60 s after their last key;
  otherwise it types after about 3 s of quiet. A send takes seconds, not milliseconds.
- `hc send` refuses a program whose status is `blocked` (exit code 9) unless `--force`.
  Kelpie never passes `--force`.
- `hc interrupt` returns `{key, outcome}`; outcome is `stopped`, `exited`,
  `still_working` or `unknown`.
- `hc wait` returns `{ended, reason, status}`. A timeout (default 180 s) is not an error
  exit but `ended: false`.

### 2.2 Shape of `hc ls --json` (shortened real output, use as test fixture)

```json
{"hidden_finished":0,"terminals":[
 {"address":"t1","agent":"claude-code","cwd":"/Users/thorsten/htdocs/phpMyFAQ","state":"live","status":"idle","turn":139,"where":"phpMyFAQ / 1"},
 {"address":"t2","agent":"claude-code","cwd":"/Users/thorsten/htdocs/phpMyFAQ-4.1","state":"live","status":"idle","turn":49,"where":"phpMyFAQ-4.1 / 1"},
 {"address":"t3","agent":"zsh","cwd":"/Users/thorsten/htdocs/www.phpmyfaq.de","state":"live","turn":11,"where":"www.phpmyfaq.de / 1"},
 {"address":"t11","agent":"zsh","cwd":"/Users/thorsten/htdocs/sandbox-watcher","state":"live","turn":0,"where":"Sandbox Watcher / 1"},
 {"address":"t12","agent":"zsh","cwd":"/Users/thorsten/htdocs/phpMyFAQ","state":"live","turn":6,"where":"phpMyFAQ / 3"},
 {"address":"t14","agent":"zsh","cwd":"/Users/thorsten/htdocs/sandbox-watcher","state":"live","turn":0,"where":"handball-trikot-bestellung.de / 1"},
 {"address":"t1f","agent":"zsh","cwd":"/Users/thorsten/htdocs/phpMyFAQ","state":"live","turn":18,"where":"maintenance-agent / 1"},
 {"address":"t1h","agent":"zsh","cwd":"/Users/thorsten/htdocs/phpMyFAQ","state":"live","turn":11,"where":"phpMyFAQ / 2"}
]}
```

What follows from it:

- The space is in `where` as `"<space name> / <tab number>"`. Space names contain
  spaces, dots and uppercase letters. Parse with the pattern `^(.*) / (\d+)$`.
- Group by `where`, **not** by `cwd` (t14 and t1f show that the two differ).
- `agent` is `"zsh"` for a free shell, otherwise the detected agent (`"claude-code"`).
- `status` exists only for agents. The words are `idle`, `working`, `done`, `blocked`
  and `error`; `hc schema` types it as a free string, so other words are possible.
  Observed: `idle` and `working`.
- When an agent exits, the tab's `status` disappears and `agent` is `"zsh"` again.
- This is the shape of the `hc` command line only. The API type `Terminal` (`hc get
  --json`, `hc events`, `hc schema`) has `labels.where` instead of `where`, an object
  `status: {app, state, …}` instead of the string, and no `agent` field.
- Addresses are not purely numeric (`t1b`, `t1f`).

### 2.3 `hc get t1`

```
t1 live, idle (turn 139)
  name: -
  parent: -
  command: /bin/zsh -l
  cwd: /Users/thorsten/htdocs/phpMyFAQ
  pid: 11139
  labels: herdr.seen=139 herdr.space=sp16a5… herdr.tab=tb361e… where=phpMyFAQ / 1
```

- Every tab is a login shell (`/bin/zsh -l`); Claude is started **inside** that shell.
- The app assigns terminals through the labels `herdr.space`/`herdr.tab` (internal IDs).
  For that reason no new terminals are created with `hc run` (see 5.2).

### 2.4 Starting the agent

The start command is `sandbox run claude` (Claude runs in the MaibornWolff Box).
`sandbox` is reliably available only in the interactive login shell.

### 2.5 USB channel

Verified with `iproxy 8080:8080` and an HTTP server on the iPad: the Mac reaches a TCP
port that an app on the iPad listens on, through usbmux. The direction is fixed: the Mac
connects to the iPad, never the other way round.

### 2.6 Prototypes

The folder `prototype/` holds three working references whose behavior the apps take over:
`space` (zsh, space logic), `mac_bridge.py`, `ipad_server.py`. Where a prototype and this
specification disagree, the specification wins.

## 3. Architecture

```
iPad app (SwiftUI)                          Mac app (menu bar)
  button grid                                 SpaceController  ── Process ──> hc
  DeckListener (TCP, loopback, port 27042)    UsbmuxClient ── /var/run/usbmuxd
        ^                                           |
        +-------------- USB (usbmux) ---------------+
                 line-delimited JSON, bidirectional
```

One Xcode project, three parts:

| Part | Kind | Contents |
|---|---|---|
| `KelpieKit` | local Swift package | protocol types, framing, space model, parser for `hc ls` |
| `KelpieMac` | macOS app, min. macOS 14 | menu bar app, `UsbmuxClient`, `HcClient`, `SpaceController` |
| `KelpiePad` | iPadOS app, min. iPadOS 17 | button grid, `DeckListener` |

The package `KelpieKit` has more than one library target. Everything of an app that has
no user interface lives in the package (`KelpieMacCore`: `HcClient`, `SpaceController`,
configuration, status source, later `UsbmuxClient`), so `swift test` covers it and the
integration test can connect both cores in one process. The app targets hold only the
user interface. The scheme `KelpieMac` runs the package tests.

Generate the project file with XcodeGen (`project.yml`) so it stays readable in the repo.
Swift 6, strict concurrency, no third-party packages.

## 4. Protocol

TCP stream, UTF-8, one JSON message per line (`\n`). Unknown fields and unknown `type`
values are ignored.

Mac → iPad:

```json
{"type":"hello","v":2,"host":"Mac mini"}
{"type":"status","spaces":[{"space":"phpMyFAQ","state":"busy","terminals":3,
  "agents":[{"address":"t1","agent":"claude-code","status":"working",
             "msg":"Running the test suite","progress":40}]}]}
{"type":"result","id":"<uuid>","ok":true,"message":"started 'sandbox run claude' in t9"}
```

iPad → Mac:

```json
{"type":"hello","v":2,"host":"iPad mini"}
{"type":"toggle","id":"<uuid>","space":"phpMyFAQ","force":false}
```

The iPad answers the Mac's `hello` with its own. Without it the Mac could not know the
iPad's version, and "both sides show a notice" below would not be possible.

Rules:

- `state` is `off` (no agent), `idle` (all agents idle), `busy` (at least one not idle)
  or `blocked` (at least one agent has the status `blocked` or `error`, that is, it
  cannot go on without a person; this wins over `busy`).
- An agent may carry `msg` (its own short text about what it is doing, cut to 200
  characters by the Mac), `kind` (why it is blocked: `permission`, `question` or `auth`)
  and `progress` (0 to 100). All three are optional.
- The text shown for a space comes from its leading agent: one with the status `blocked`
  or `error` first, else the first that is not idle. A space that is `blocked` because
  of an `error` is labelled „Fehler“ instead of „blockiert“; the color is the same.
- The protocol version is 2. Version 1 had neither `blocked` nor the three agent fields.
- The Mac sends `status` on every change, and at least every 2 s as a heartbeat.
- The iPad counts as disconnected when no `status` arrived for 6 s.
- A `toggle` on a space in state `busy` or `blocked` without `force:true` is rejected
  with `ok:false`.
- If `v` does not match, both sides show a version mismatch notice and toggle nothing:
  the iPad sends no `toggle`, and the Mac answers any `toggle` with `ok:false`. The Mac
  also rejects a `toggle` that arrives before the iPad's `hello`.
- A `result` with `ok:true` does not end the button's "…"; only the changed state in a
  later `status` does.
- When the connection closes, the iPad shows "disconnected" at once, without waiting 6 s.

## 5. Mac app

### 5.1 `HcClient`

- Protocol `HcClient` with `listTerminals()`, `get(_:)`, `send(_:text:)`, `interrupt(_:)`, `wait(_:)`;
  the real implementation uses `Process` with an argument array, **never** a shell line.
- Path to `hc`: a setting, defaulting to the result of `command -v hc` in the user's
  login shell (`/bin/zsh -lic`) on first launch, because an app started from the Finder
  does not have the shell's `PATH`; show errors clearly.
- `hc wait` is called with `--timeout 30`. `HC_TERMINAL_ID` is removed from the
  environment of every `hc` call. With it set, `hc send` wraps the text in
  `<hc from="…">…</hc>`, which a shell cannot run (observed, see `docs/findings.md`).
- A second implementation `FakeHcClient` for tests.

### 5.2 Starting a space (`up`)

1. If an agent already runs in the space (`agent != "zsh"`): do nothing, report success.
2. Run the space's optional `up` hook (see 5.4).
3. Determine the agent command; if it is `none`, stop here.
4. The target is the free shell (`agent == "zsh"`) with the lowest tab number that sits
   at its prompt. `hc ls` lists a shell that runs a program (`sleep`, `vim`) as `zsh`
   too, so each candidate is checked with `hc get <t> --json`: it is at the prompt when
   `foreground.pid == pid`. If there is none: error "no free shell tab".
5. `hc send <t> "<agent command>"`.

### 5.3 Stopping a space (`down`)

For every agent terminal of the space:

1. If `status != "idle"`: `hc interrupt <t>`, then `hc wait <t>`. If the wait comes back
   with `ended: false`, stop with an error for this terminal and do not send `/exit`.
2. `hc send <t> "/exit"`, without `--force`. If `hc` refuses (for example because the
   agent is `blocked`), report its error message; the space stays as it is.

Afterwards run the optional `down` hook, but only if every agent of the space got its
`/exit`; the hook does not tear things down under an agent that could not be stopped.
**`hc kill` and `hc rm` are never applied to
shell tabs**: that would end the login shell and with it the tab in the space.

### 5.4 Configuration

File `~/.config/kelpie/spaces.json`, optional. Without it, every space uses
`agent = "sandbox run claude"` and no hooks.

```json
{
  "defaults": { "agent": "sandbox run claude" },
  "prospektor": { "up": "docker compose up -d", "down": "docker compose down" },
  "download.phpmyfaq.de": { "agent": "none" },
  "sandbox": { "hidden": true }
}
```

- Spaces without an entry still appear; the list always comes from `hc ls`.
- `"hidden": true` in a space's own entry keeps it out of the Mac menu and off the iPad;
  it then triggers no notifications either. Nothing changes in Herdr, and the space
  stays listed in the settings so it can be shown again. `defaults` cannot hide.
- Hooks run through `/bin/zsh -lc` in the `cwd` of the tab with the lowest number.
  Only hooks from this file are ever executed, never text from the iPad.
- Reload the file when it changes.
- The file stays the only place the configuration lives; the settings window writes to
  it. A save changes only the keys `agent`, `up`, `down` and `hidden` of the one entry being
  edited: other entries and keys the app does not know are kept, an entry without values
  is removed. The file is rewritten with sorted keys, so hand-made formatting is lost.
  The app never overwrites a file it cannot read.
- A file that exists but is not valid JSON of this shape is an error, not "no file":
  every toggle is rejected with the reason until the file is fixed, and the menu shows it.
- A hook that fails (exit code other than 0, or no result within 300 s) fails the toggle.
  A failed `up` hook starts no agent.

### 5.5 `UsbmuxClient`

A direct client for the usbmuxd service of macOS, without `iproxy`:

- Unix socket `/var/run/usbmuxd`.
- Messages: 16-byte header (length, version 1, type 8 = plist, tag; each UInt32 little
  endian), followed by an XML plist. `length` includes the 16 header bytes.
- Request keys: `MessageType`, `ClientVersionString`, `ProgName`, `kLibUSBMuxVersion` (3).
  Replies are `MessageType = "Result"` with `Number` and echo the request's tag.
- `Listen` is answered with one `Result` (`Number == 0`); after that the socket delivers
  events. `Attached` carries a dict `Properties` with `DeviceID`, `SerialNumber` and
  `ConnectionType` (`"USB"` or `"Network"`). `Detached` carries `DeviceID` at the top level.
- `Connect` goes over a **second, new socket** per connection; the `Listen` socket stays
  open for events. `Connect` with `DeviceID` and `PortNumber` (port in network byte order,
  so 27042 is sent as 41577) turns that socket into the tunnel to the iPad when the result
  is `Number == 0`. Result 3 = connection refused (iPad app not listening), 2 = bad device.

These details are checked against the libusbmuxd source and against the usbmuxd of this
Mac with no device attached (see `docs/findings.md`, 3a and 3a-live). Not every reply
has a `MessageType` (`ListDevices` answers with only `DeviceList`).

Behavior: for every attached device try port 27042, retry every 2 s on failure. When the
connection drops, go back to waiting. USB devices only, no Wi-Fi sync: ignore every
`Attached` whose `ConnectionType` is not `"USB"`.

Wrap the transport in a protocol `DeckTransport`, with a second implementation over plain
TCP on `127.0.0.1` for tests and the iPad simulator. The simulator shares the Mac's
loopback interface, so the Mac app reaches the simulated iPad app at `127.0.0.1:27042`.

### 5.6 User interface

- `MenuBarExtra`, no Dock icon. The icon shows connected/disconnected.
- Menu: list of all spaces with their state and the agent's text, a click toggles (with a
  confirmation on `busy` and `blocked`).
- Settings, tab "Allgemein": path to `hc`, agent command, launch at login
  (`SMAppService`), notifications, the simulator switch.
- Notifications (`UserNotifications`), each with its own switch: when a space becomes
  `blocked` (on by default), and when a space goes from `busy` to `idle`, that is, its
  agent finished (off by default). Only a change between two consecutive lists counts;
  the first list after a start reports nothing. One notification per space, a newer one
  replaces the older. macOS asks for permission when a switch is on.
- Settings, tab "Spaces": a form for `spaces.json` (see 5.4). The list shows "Vorgabe für
  alle" (the entry `defaults`), every space of the current `hc ls`, and under "Nicht
  aktiv" the entries whose space is not in `hc ls` right now. Per entry: the agent
  (use the default, own command, or no agent), the `up` hook, the `down` hook, and
  for a space the switch "In Kelpie ausblenden".
  "Konfigurationsdatei öffnen" stays for editing by hand.
- No App Sandbox (it calls `hc` and opens `/var/run/usbmuxd`), Hardened Runtime on.

### 5.7 Status source

`hc ls --json` is the only source of the space list. Start by polling it every second;
send `status` only on change.

`hc ls` does not print an agent's `msg`, `kind` or `progress`. After each `hc ls`, the
Mac therefore runs `hc get <t> --json` once per agent terminal (never for shells) and
takes the three values from its `status`, but only if that `status.state` equals the
status `hc ls` reported; otherwise the text would belong to another moment. A failing
`hc get` costs only the text.

`hc events` (verified, see `docs/findings.md`, point 2) is used as a trigger, not as a
data source: its first line is a snapshot, then come JSON-RPC notifications
(`"method":"event"` with `params.type`, `params.terminal`, `params.seq`; `"heartbeat"`
every 15 s). The event data is in the API shape and partial, and it has no `agent` field,
so the space list is not rebuilt from it. Instead:

- Every `event` line of type `created`, `finished`, `removed`, `lost`, `restarted`,
  `status` or `labels` triggers an immediate `hc ls --json` (coalesced, at most one
  running at a time). Other types and `heartbeat` trigger nothing.
- While the event stream is alive (a line within the last 20 s), the poll interval is
  5 s instead of 1 s. If `hc events` exits or goes silent, fall back to 1 s polling and
  restart it after 5 s.

## 6. iPad app

- `DeckListener`: `NWListener` on port 27042, **loopback only**. Exactly one connection;
  a new one replaces the old one.
- Button grid with `LazyVGrid`, adaptive, for iPad mini in portrait and landscape.
  Colors: gray `off`, green `idle`, orange `busy`, red `blocked`. Show the state as text
  as well, not only as color. Above the state, in small type and at most two lines, the
  agent's `msg`; for a blocked agent without `msg` a sentence derived from `kind`
  („wartet auf eine Erlaubnis“, „wartet auf eine Antwort“, „wartet auf eine Anmeldung“).
- A tap sends `toggle`; the button shows "…" until the state changes or a `result` with
  `ok:false` arrives (then show the error as a banner). Timeout 30 s.
- A tap on `busy` or `blocked` asks for confirmation and only then sends `force:true`.
- A button pulses with a white border for 6 s when its space becomes `blocked` or goes
  from `busy` to `idle`. Changes that happened while disconnected do not count: the
  first `status` of a connection triggers nothing. Can be turned off in the menu. The
  iPad derives this from consecutive `status` messages; the protocol is unchanged.
- Header: connection state, Mac name from `hello`, "n of m active".
- Disconnected: buttons grayed out, last known state stays visible.
- Keep the screen awake while connected (`isIdleTimerDisabled`), can be turned off.
- Order: as delivered by the Mac. There the spaces are sorted alphabetically,
  case-insensitive, and with the setting "Aktive Spaces zuerst anzeigen" (on by default)
  grouped by state first: `blocked`, `busy`, `idle`, then `off`. Hidden spaces are not
  sent. The same list is the Mac menu. Buttons animate to their new place.
- UI language is German (labels: „aus“, „bereit“, „arbeitet“, „blockiert“, „Mac verbunden“,
  „Mac nicht verbunden“, „n von m aktiv“), dark mode by default.

## 7. Security

- The iPad listener binds to loopback only and is not reachable over Wi-Fi.
- The Mac toggles only spaces that occur in the current `hc ls`. Everything else: `ok:false`.
- Text from the iPad never reaches a shell line. Only the configured agent command or
  `/exit` is passed to `hc send`.
- Messages over 64 KB and invalid JSON close the connection.

## 8. Tests and build

Unit tests (`KelpieKit`, run with `swift test`):

- Parser for `hc ls` with the fixture from 2.2: 6 spaces, correct tab numbers,
  `phpMyFAQ` = `idle`, `maintenance-agent` = `off`, space names with spaces and dots.
- State derivation `off`/`idle`/`busy`, including unknown `status` values (count as `busy`).
- Framing: split and concatenated lines, oversized message, invalid JSON.
- Configuration: defaults, overrides, `agent: none`, missing file.

Tests of the space logic with `FakeHcClient`:

- `up` picks the free shell with the lowest tab number and sends exactly the agent command.
- `up` with a running agent sends nothing.
- `down` on `idle` sends only `/exit`; on `busy` first `interrupt`, `wait`, then `/exit`.
- No test path calls `kill` or `rm`.
- `toggle` on an unknown space, and on `busy` without `force`, is rejected.

Integration test: connect the Mac core and the iPad core over the TCP transport on
`127.0.0.1`, run a `toggle`, check the status sequence and the disconnect detection.

Build:

```bash
xcodegen generate
swift test --package-path KelpieKit
xcodebuild -scheme KelpieMac -destination 'platform=macOS' build test
xcodebuild -scheme KelpiePad -destination 'generic/platform=iOS' build
```

Signing: automatic, `DEVELOPMENT_TEAM` from a `Local.xcconfig` that is not checked in.
Ask the user for the team ID and the bundle prefix. Install on the iPad with
`xcrun devicectl device install app`.

Acceptance on the device (together with the user, on a non-critical space such as `Voltopia`):

1. Plug in the iPad: both sides show "connected" within 5 s.
2. All spaces of `hc ls` appear (14 on 2026-11-29), `phpMyFAQ` and `phpMyFAQ-4.1` green.
3. Tap `Voltopia`: the agent starts in the first tab, the button turns green.
4. Tap again: the agent ends, the shell tab stays, the button turns gray.
5. Pull the cable: the iPad shows "disconnected"; plug it back in: it reconnects by itself.
6. Quit and relaunch the Mac app: the iPad reconnects without restarting the iPad app.

## 9. Open points – clarify first

1. ~~Which `status` values exist besides `idle`?~~ Answered: `idle`, `working`, `done`,
   `blocked`, `error` (see 2.2).
2. ~~Format of `hc events`: is it usable as the push source for 5.7?~~ Answered: usable
   as a trigger (see 5.7).
3. ~~Do usbmux connections arrive on loopback on the iPad?~~ Answered: yes, verified on
   the device. The listener stays bound to loopback.
4. ~~Does a loopback `NWListener` trigger the Local Network prompt?~~ Answered: no prompt
   appeared on the iPad (iPad mini, 2026-11-29). No usage description is set.
5. ~~Does `/exit` end Claude Code cleanly inside the Box as well, and does the shell
   return to the prompt? Does the Box shut down with it?~~ Answered: yes to all three
   (reported by the user after the device acceptance).
6. ~~Can you tell whether a `zsh` sits at the prompt or runs a foreground program?~~
   Answered: not from `hc ls`, but from `hc get` (see 5.2, step 4). A plain program does
   not change `agent`, so the rule from 2.2 holds.
7. ~~If the agent's input field holds a draft, `/exit` is appended instead of executed.~~
   Answered: stopping through Kelpie works with a draft in the input field too (tested by
   the user). No `hc keys` step is added.
8. ~~May a self-signed, non-notarized app launch on the target Mac?~~ Answered: the target
   Mac is another machine, and Gatekeeper rejects the build there ("Unnotarized Developer
   ID"). The Mac app is therefore built with `Scripts/release-mac.sh`: Release, Developer
   ID signature, notarization, stapling. The notarized app runs on the target Mac (confirmed by the
   user).

Record the results in `docs/findings.md` and adjust this specification wherever reality
differs.

## 10. Order of work

1. Clarify open points 1 to 3.
2. `KelpieKit` with tests.
3. Mac core: `HcClient`, `SpaceController`, configuration, with tests. A menu bar app
   that toggles locally. From here on the Mac app is usable on its own.
4. iPad app against the TCP transport in the simulator.
5. `UsbmuxClient`, then acceptance on the device.
6. Launch at login, settings, icons, README.

Build and test after every step; show steps 3 and 5 to the user for acceptance.
