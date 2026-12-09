# Findings for SPEC.md section 9

Status as of 2026-11-29. Each point says what was checked, how, and what is still open.
Nothing in this file is assumed; anything not observed is marked "not verified".

## Environment

Second session, on the Mac itself (the first one ran in a Linux container and could only
read the libusbmuxd source).

| Tool | Version / place |
|---|---|
| `hc` | 0.1.22, `/Users/thorsten/.local/bin/hc` |
| Swift | 6.4.2 |
| Xcode | 27.2 (27B52) |
| XcodeGen | `/opt/homebrew/bin/xcodegen` (build-time tool only) |
| usbmuxd socket | `/var/run/usbmuxd`, mode `srw-rw-rw-`, owner root |

Only read-only `hc` commands were run: `--help`, `--skill`, `schema`, `ls`, `get`,
`events`. No `~/.config/herdr-core/config.toml` exists, so all hc defaults apply
(`draft_wait` 60 s, `wait_timeout` 180 s).

Repository layout differs from the brief: `SPEC.md` and `prototype/` live under `docs/`.

## Point 1: `status` values besides `idle`

**Verified** with `hc schema` (OpenRPC, herdr-core 0.1.22), `hc --skill`, `hc ls --json`
and `hc get <t> --json`.

- The status words are **`idle`, `working`, `done`, `blocked`, `error`**
  (`hc --skill`: "Status comes from the program's OSC 7501 reports"; schema `Status.state`:
  "idle, working, done, blocked or error").
- The schema types the word as a free string, not an enum ("Words are the program's own;
  nothing is translated"). Other words are therefore possible. SPEC.md treats every
  word other than `idle` and `done` as `busy`.
- Observed live: `idle` (t1, t2) and `working` (t1j, this session).
- **`done` observed on 2026-11-29** (`hc ls --json`, run by the user): t1 (phpMyFAQ,
  turn 142) and t1j (the agent's own session, which had ended its turn and waited for
  the user) both had `"status":"done"`. So Claude Code reports `done` after a finished
  turn, while it waits at its prompt. Kelpie counted it as `busy` and showed phpMyFAQ
  as working; it now counts as `idle`. Not known: what turns `done` back into `idle`
  (t2 was `idle` in the same listing).
- Meaning according to the manual:
  - `blocked`: a person is needed (permission, question or auth). **`hc send` refuses a
    blocked program** (exit code 9, error kind `blocked`) unless `--force`, and the manual
    says not to use `--force` to bypass a permission decision.
  - `error`: "read why, then send or kill".
  - `done`: not explained further. `turn` "goes up each time the status leaves `working`".
- Status disappears again when the agent exits: "On Unix, status clears when the root
  interactive shell returns to the foreground." Observed: t3 has `reported: true`,
  `turn: 11`, `status: null`, and `hc ls` lists it as `agent: "zsh"` without `status`.
  So a tab goes back to "free shell" after the agent ends. Good for 5.2 and 5.3.

### `hc ls --json` is a CLI projection, not the API shape

`hc ls --json` prints `address`, `agent`, `cwd`, `state`, `status` (a plain string, only
when set), `turn`, `where`. The API type `Terminal` (`hc get --json`, `hc events`,
`hc schema`) is different:

| `hc ls --json` | `Terminal` (API) |
|---|---|
| `where: "phpMyFAQ / 1"` | `labels.where` |
| `status: "idle"` | `status: {"app":"claude-code","state":"idle", "msg"?, "title"?, "kind"?, "progress"?}` or `null` |
| `agent: "claude-code"` | no such field. For agents it equals `status.app`. |
| `agent: "zsh"` | no such field. Matches `foreground.name` (`"zsh"`) on every free shell seen. |

`cwd` in JSON is the launch folder; the current folder is `foreground.cwd` (`hc get`
only). Example: t1j has `cwd: …/phpMyFAQ` but `foreground.cwd: …/Kelpie`.

What `agent` says for a shell that runs a plain program: see point 6 below. It stays
`"zsh"`.

### Other `hc` facts that matter for Kelpie

- `hc send` "waits for a person's unfinished draft": up to 60 s after the person's last
  key (`draft_wait`), otherwise it types after about 3 s of quiet. A `send` can therefore
  take from about 3 s up to a minute. Relevant for point 7 and for the 30 s button timeout.
- `hc send --if idle|working` types only if the status is exactly that (else exit code 10,
  `status_mismatch`). Not used by SPEC.md so far; a candidate to make `/exit` safer.
- `hc send` JSON result: `{turn, status, started, wait}`; `started` is null for programs
  without status (a shell).
- `hc interrupt` presses `esc` for programs that report status, else `ctrl+c`, watches 10 s
  (`--timeout`) and returns `{key, outcome}` with outcome `stopped`, `exited`,
  `still_working` or `unknown`. It "never escalates".
- `hc wait <t>` returns at once if the program is not working. Default timeout 180 s; a
  timeout is not an error but `{ended: false, reason: "timeout"}`. The caller has to look
  at `ended`.
- Errors: JSON `{error: {kind, message, hint}}` on stderr. Exit codes: 3 `not_found`,
  7 `needs_target`, 9 `blocked`, 10 `status_mismatch`, 11 `finished`.
- `hc keys <t> <keys...>` exists (`enter`, `esc`, `ctrl+c`, …), for point 7.
- There are 14 spaces today, not 13: the space `Kelpie` (t1j, t1k) is new.

## Point 2: format of `hc events`

**Verified** by running `hc events` piped for 45 s and reading `events.subscribe` in
`hc schema`.

Line 1 is a snapshot, the result of `events.subscribe`:

```json
{"channel":null,"seq":849,"terminals":[ { …full Terminal object… }, … ]}
```

After that, one JSON-RPC notification per line:

```json
{"jsonrpc":"2.0","method":"event","params":{"type":"status","terminal":"t1j","seq":852,"data":{"reported":true,"status":{"app":"claude-code","msg":"…","state":"working"},"records":{…}}}}
{"jsonrpc":"2.0","method":"heartbeat","params":{"seq":853}}
```

- Event types (schema): `created`, `lost`, `restarted`, `keep`, `finished`, `removed`,
  `status`, `turn`, `title`, `labels`, `size`, `doc`.
- `heartbeat` every 15 s (observed twice in 45 s, each with the current `seq`).
- A subscriber that fell behind gets `missed` plus a fresh snapshot; events whose `seq` is
  not above the snapshot's must be ignored.
- `data` carries only the changed fields, in the API shape (see the table above), not in
  the `hc ls` shape.
- `status` events fire on every change of the status record, including `msg`. A working
  agent produces several per minute.
- There is no `foreground` event. A shell that starts a plain program produces no event
  that says so (as far as the type list goes; not observed).

**Verdict: usable as a trigger, not as the data source.** Rebuilding the `hc ls`
projection (`agent`, `where`) from partial API-shaped event data would mean guessing how
`hc ls` derives `agent`. Kelpie instead keeps `hc ls --json` as the only source of the
space list and uses the event stream to know *when* to run it. See SPEC.md 5.7.

## Point 3: usbmux

### 3a. Protocol details against the libusbmuxd source: verified

Source: `github.com/libimobiledevice/libusbmuxd`, commit
`9e277ffea2f43d95e1c39af5a181958547b88592` (2026-11-25), files
`include/usbmuxd-proto.h` and `src/libusbmuxd.c`. Re-read on the Mac on 2026-11-29; the
line numbers below match.

| SPEC.md 5.5 says | Source says | Verdict |
|---|---|---|
| Unix socket `/var/run/usbmuxd` | `USBMUXD_SOCKET_FILE "/var/run/usbmuxd"` (proto.h:32) | correct |
| 16-byte header: length, version, type, tag, each UInt32 | `struct usbmuxd_header { length; version; message; tag; }`, packed, 4 × `uint32_t` (proto.h:62) | correct |
| version 1 | `proto_version = 1` for plist messages (libusbmuxd.c:138). `USBMUXD_PROTOCOL_VERSION 0` in the header file is the old binary protocol. | correct |
| type 8 = plist | `MESSAGE_PLIST = 8` (proto.h:57) | correct |
| little endian | The struct is sent in host byte order, without conversion. On every Mac that is little endian. | correct in practice |
| body is an XML plist | `plist_to_xml` / `plist_from_xml` | correct |
| `Attached` has `Properties.DeviceID`, `Detached` has top-level `DeviceID` | libusbmuxd.c:475 and :496 | correct |
| `Connect` with `DeviceID` and `PortNumber` in network byte order | `plist_new_uint(htons(port))` (libusbmuxd.c:839) | correct |
| a new socket per `Connect` | `usbmuxd_connect` opens its own socket | correct |

Details:

- **`length` includes the 16 header bytes** (proto.h:63). Reject a received `length < 16`.
- **Request plist keys** (`create_plist_message`, libusbmuxd.c:793): `MessageType`
  (string), `ClientVersionString` (string), `ProgName` (string), `kLibUSBMuxVersion`
  (uint, 3), `BundleID` (string, optional). `Connect` adds `DeviceID` (uint) and
  `PortNumber` (uint).
- **`PortNumber` for port 27042:** 27042 = `0x69A2`, byte-swapped `0xA269` = **41577**.
- **Replies** are plists with `MessageType = "Result"` and `Number` (uint). They echo the
  request's `tag`. Result codes (proto.h:39): 0 OK, 1 bad command, 2 bad device,
  3 connection refused, 6 bad version.
  - 3 is what to expect while the iPad app is not listening: retry after 2 s.
  - 2 means the device is gone: drop it and wait for the next `Attached`.
- **`Listen` handshake:** send `Listen`, read one `Result` with `Number == 0`, after that
  the same socket only delivers events.
- **Events:** `Attached` with nested `Properties` (`DeviceID` uint, `SerialNumber` string,
  `ConnectionType` string, `ProductID` uint); `Detached` and `Paired` with top-level
  `DeviceID`. `Paired` is not needed.
- **USB only:** `ConnectionType` is `"USB"` or `"Network"` (libusbmuxd.c:324).

### 3a-live. The same against Apple's usbmuxd on this Mac: verified (no device attached)

A throwaway probe script (not part of the product) opened `/var/run/usbmuxd` as the
normal user and sent three requests with the header and keys above:

| Request | Reply header (length, version, type, tag) | Reply plist |
|---|---|---|
| `ListDevices`, tag 7 | (237, 1, 8, 7) | `{"DeviceList": []}` |
| `Listen`, tag 9 | (294, 1, 8, 9) | `{"MessageType":"Result","Number":0}`, then silence |
| `Connect` to `DeviceID` 9999, `PortNumber` 41577, tag 11 | (294, 1, 8, 11) | `{"MessageType":"Result","Number":2}` |

So Apple's service accepts the framing (version 1, type 8, little endian, length including
the header), echoes the tag, needs no special privileges, and answers a bad device with 2.
The `ListDevices` reply has **no** `MessageType`; a parser must not require it.

### 3a-device. With the iPad mini plugged in: `Attached` and result 3 verified

Same probe on 2026-11-29, iPad mini (6th generation) on the cable, Kelpie not yet
installed on it:

- `Listen` answered `Result 0` and then, with tag 0, one `Attached`:
  top-level `DeviceID: 1` and `MessageType`, and `Properties` with `ConnectionType: "USB"`,
  `DeviceID: 1`, `SerialNumber` (25 characters, with a dash), `USBSerialNumber`
  (24 characters), `ProductID`, `LocationID`, `ConnectionSpeed`. So `DeviceID` is present
  both at the top level and in `Properties`; Kelpie reads it from `Properties`, as
  libusbmuxd does.
- `Connect` with `DeviceID: 1`, `PortNumber: 41577` answered `Result 3` (connection
  refused), as expected while no app listens on 27042.

Still open: a successful `Connect` (needs the app on the iPad).

### 3b. Do usbmux connections arrive on loopback on the iPad?

**Verified: yes.** On 2026-11-29 the iPad app ran on an iPad mini (6th generation) with
its listener bound to `127.0.0.1:27042` only, and the Mac app connected to it through
usbmuxd (`Connect` answered 0; the Mac app held a second socket to `/var/run/usbmuxd`
and no TCP connection). The binding stays as in SPEC.md sections 6 and 7.

### Acceptance on the device (SPEC.md section 8)

Run by the user on 2026-11-29 with the space Voltopia; checks 1 to 5 reported as ok:
connected within seconds, all 14 spaces with the right colors, a tap starts the agent in
the first tab, a second tap ends it and the shell tab stays, pulling the cable shows
"disconnected" and plugging it in reconnects. For check 6 the Mac app was quit and
relaunched; the tunnel came back within seconds while the iPad app kept running.

Needed once on the iPad: Developer Mode (Settings, Privacy & Security). Xcode registered
the device in the developer account during the first device build.

## Point 6: a shell at the prompt versus a shell that runs a program

**Verified** on 2026-11-29 with the user's go-ahead: `hc send t9 "sleep 60"` in Voltopia,
then `hc ls --json` and `hc get t9 --json` while it ran.

| | at the prompt | while `sleep 60` runs |
|---|---|---|
| `hc ls`: `agent` | `"zsh"` | `"zsh"` (unchanged, no `status`) |
| `hc get`: `foreground.name` | `"zsh"` | `"sleep"` |
| `hc get`: `foreground.pid` | 11163, equal to `pid` | 41282, different from `pid` 11163 |
| `hc get`: `title` | `thorsten@…:~/htdocs/Voltopia` | `sleep 60` |

- The rule `agent != "zsh"` from SPEC.md 2.2 is safe: a plain program does not turn a
  tab into an agent, so the space stays `off` and `down` never touches such a tab.
- `hc ls` cannot tell a shell at the prompt from one that runs a program; `hc get` can.
  Kelpie's test is `foreground.pid == pid` (the tab's own shell is the foreground
  process). It does not depend on the shell's name.
- The only event for the tab during the test was `title`; there is no foreground event.
- The send took 5.2 s (the quiet pause) and returned
  `{"started":false,"status":null,"turn":0}`: for a shell, `started` says nothing.

### Side finding: `hc` tags text that comes from one of its own terminals

The first attempt ran from a Claude Code session inside Herdr, with `HC_TERMINAL_ID=t1j`
in the environment. hc then typed `<hc from="t1j">sleep 60</hc>` into the shell, which
answered `zsh: parse error near '\n'`; nothing ran. With the variable removed
(`env -u HC_TERMINAL_ID hc send …`) the plain text arrived.

Kelpie removes `HC_TERMINAL_ID` from the environment of every `hc` call, so this cannot
happen even if the app is started from a Herdr tab. A second way to get the same effect
is `notes = false` in `~/.config/herdr-core/config.toml`; Kelpie does not rely on it.

## Point 4: Local Network prompt

**Verified: no prompt.** The user ran the iPad app on the device on 2026-11-29 (first
launch after installation, listener on `127.0.0.1:27042`, connection from the Mac through
usbmux) and reported that no Local Network dialog appeared. `Info.plist` therefore has no
`NSLocalNetworkUsageDescription`.

## Point 5: `/exit` inside the Box

**Confirmed by the user** on 2026-11-29, not observed by the agent: after `/exit` (sent
by Kelpie in acceptance check 4 on Voltopia) Claude Code ends, the shell returns to its
prompt, the tab stays, and the Box shuts down with it. 5.3 needs no extra step for the Box.

## Point 7: `/exit` with a draft in the agent's input field

**Confirmed by the user** on 2026-11-29, not observed by the agent: stopping a space
through Kelpie ends the agent even when its input field holds a draft. How exactly was
not recorded (hc holds a send back for up to 60 s after the person's last key, see point
1). Kelpie sends only `/exit` and presses no keys first.

## Point 8: launching on the target Mac

The target Mac is not the development Mac (stated by the user, 2026-11-29).

**Verified on the development Mac:** `Scripts/release-mac.sh --no-notarize` produces a
universal (x86_64 and arm64) Release build signed with "Developer ID Application", with
Hardened Runtime, a secure timestamp and no `get-task-allow` entitlement.
`spctl --assess --type execute` rejects it with `source=Unnotarized Developer ID`. So
without notarization it will not start on another Mac by a double click.

**Notarized** on 2026-11-29 with `Scripts/release-mac.sh`: Apple's notary service
answered `Accepted`, the ticket was stapled, and `spctl --assess --type execute` now says
`accepted`, `source=Notarized Developer ID`. The result is `.build/dist/Kelpie.zip`.

**Confirmed by the user** on 2026-11-29, not observed by the agent: the notarized app
was installed on the second Mac and works there, including the USB connection to the
iPad and "Bei der Anmeldung starten" (the login item through `SMAppService`).

## Where an agent's short text comes from

Checked on 2026-11-29 for the `blocked` state and the text under the space name.

- `hc ls --json` prints only the status word. For the terminal of this session it gave
  `"status":"working"` and nothing else about the status.
- `hc get <t> --json` has the whole record: `status: {"app":"claude-code","msg":"…",
  "state":"working"}`. The schema (`Status`) also lists `kind` ("permission, question or
  auth (blocked only, when the program said)"), `progress` ("0..100") and `title`.
- Read-only run of the Mac core against the real `hc`: the space of this session came
  back as `busy` with the `msg` of the command that was running at that moment.

**Confirmed by the user** on 2026-11-29, not observed by the agent: with a real agent in
the space phpMyFAQ that waited for a person, the red state worked. Which parts were
looked at was not recorded in full; stopping the blocked space from Kelpie worked, so
the interrupt before `/exit` clears the open question well enough for `hc send`.

**Not observed by the agent:** a real agent in the state `blocked`, and therefore neither
a real `kind` nor what `hc interrupt` does to an open permission question. The red state and
its texts are tested with the fake `hc` only. What is known from the manual: `hc send`
refuses a blocked program without `--force`, which Kelpie never passes; if the interrupt
does not clear the block, stopping the space fails with hc's message.

## Since when an agent has its status

Checked on 2026-11-29 with `hc` 0.1.22, read-only, after 0.4.0 was built on the
assumption that `hc` has no such time.

- `hc get <t> --json` has `status_ms` at the top level of the terminal. The schema
  (`Terminal`) describes it: "When that word last changed, ms since the epoch; null if
  it never said." `hc ls --json` does not print it.
- Observed on three agents: two resting ones (`done`, `idle`) carried times three and
  more hours old, and a working one a time about two minutes old. Read three times
  within 16 s, none of the three values moved while the status word stayed the same.
- Not observed: whether a new `msg` under the same word leaves `status_ms` alone over a
  longer stretch. The schema says it follows the word.
- The terminal also has `created_ms` and `finished_ms`, and `turn` ("Goes up each time
  the status leaves `working`").

What this means: the time a space has been in its state need not start with the Mac
app. 0.4.0 does not use `status_ms`; it stamps the changes it sees itself. 0.4.1 takes
`status_ms` and falls back to its own stamps (SPEC.md 5.7).

## Features of 0.4.1 to 0.4.10 on the real devices

**Confirmed by the user** on 2026-11-29, not observed by the agent. These were built and
tested against the fake `hc` only; the user then tried each on the Mac and the iPad mini
and reported that all of them worked. Which spaces and which cases were tried was not
recorded.

- The tone on the iPad when a space starts to need you (0.4.1).
- The stop button on the Mac's notifications (0.4.3).
- "Interrupt only" for a working space (0.4.5).
- "Stop all ready spaces" (0.4.6).
- Restarting a space (0.4.8), including that a shell is back at its prompt within the
  30 s the Mac waits after `/exit`, with the real Box.
- The global shortcut: recording it in the settings and opening the menu with it (0.4.9).
- Dimming the iPad's screen and getting the brightness back (0.4.10).

Not part of this: the note for an unchecked `hc` version with a real other version
(0.4.7), and the submenu with a real failed hook's output (0.4.4). Those were seen in
the demo mode or covered by tests only. The symbol per space (0.4.11) was not part of
it either; the user confirmed it on 2026-11-30 (see below).

## Features of 0.4.12 to 0.4.14 on the real devices

**Confirmed by the user** on 2026-11-29, not observed by the agent. The user tried each
on the Mac and the iPad mini and reported that they work. Which cases were tried was not
recorded.

- The line "Installiert bis …" in the iPad's "…" menu (0.4.12): the date of the embedded
  development profile is read on the real device.
- The quiet hours for the Mac's notifications (0.4.13).
- The note about a newer version (0.4.14).

Not part of this: the warning itself before the iPad app expires (0.4.12). The installed
profile runs until 2027-11-29, so the notice is not due yet; its texts and thresholds
are covered by tests only.

## Actions (0.5.0 and 0.5.1) on the real devices

**Confirmed by the user** on 2026-11-29, not observed by the agent: after trying the
actions on the Mac and the iPad mini, the user reported that they work, and on asking
that this includes an action with `"tab": true`, which is typed into a shell tab with
the real `hc send`. Until then both kinds had run against the fakes only. Which
commands and spaces were used was not recorded.

## The symbol per space (0.4.11) on the real devices

**Confirmed by the user** on 2026-11-30, not observed by the agent: the user reported
that the symbol per space works. Which symbols and spaces were tried was not recorded.

## Pinning and an own order (0.5.2) on the real devices

**Confirmed by the user** on 2026-11-30, not observed by the agent: the user reported
that pinning a space and giving it a place work. The agent had suggested these steps:
pin a space that is off and see it at the front of the Mac menu and the iPad's grid,
toggle it and see it stay there, give a second space the place 1, then pin that one
too. Which of them were tried was not recorded.

## The shortcut per space (0.5.3) on the real devices

**Confirmed by the user** on 2026-11-30, not observed by the agent: the user reported
that the shortcut per space works. With that, several hot keys registered through
Carbon's `RegisterEventHotKey` at once, told apart by their id, work on the real Mac.
Which spaces, keys and states were tried was not recorded.

The shortcut that opens the menu, whose line in the settings was rebuilt in 0.5.3 to
share the recorder, was confirmed by the user separately on 2026-11-30 ("works"), again
not observed by the agent. Whether it was recorded anew or only pressed was not said.

## The list of a space's agents (0.6.0) on the real devices

**Confirmed by the user** on 2026-11-30, not observed by the agent: the user reported
that the list of agents works. When the agent looked shortly before, no space on the
Mac had more than one agent, so the user must have started a second one for the test.
How many agents, in which states and whether the tab numbers were looked at was not
recorded.

## The board on an iPhone (0.7.0)

Observed by the agent on 2026-11-30:

- In the iPhone simulator (iPhone 18 Pro), fed with invented spaces over
  127.0.0.1:27042: held upright the app shows one column of buttons, six of them
  without scrolling, with the number of agents, the symbol and the progress bar. The
  landscape was not looked at.
- A real iPhone (iPhone18,1, iOS 27.2.1) on the cable is listed by usbmux next to the
  iPad. Building for it needed Developer Mode switched on on the iPhone (the entry in
  Settings → Privacy & Security only showed up after the Mac had tried to use the
  device for development; the user did not see it at first) and
  `-allowProvisioningDeviceRegistration`, which registers the device in the developer
  account.

**Confirmed by the user** on 2026-11-30, not observed by the agent: with the app on the
real iPhone, the user reported that the iPhone layout works. The agent had suggested
unplugging the iPad, checking the single column, the Mac menu's "iPhone verbunden", the
landscape, a tap and a long press. Which of them were tried was not recorded.

## An iPad and an iPhone at the same time (0.8.0) on the real devices

**Confirmed by the user** on 2026-11-30, not observed by the agent: with the iPad mini
and the iPhone on the same Mac, the user reported that both at the same time work. With
that, two usbmux tunnels to two devices, each opened with its own `Connect`, work side
by side on the real Mac; until then only the fake usbmuxd and two TCP listeners in the
tests had shown it. The agent had suggested checking the two lines in the Mac's menu
and that a tap on one device shows on the other. Which of them were tried, and whether
a device was unplugged meanwhile, was not recorded.

## Several agent commands per space (0.9.0) on the real devices

**Confirmed by the user** on 2026-11-30, not observed by the agent: the user reported
that several agent commands per space work. Until then a start with a named agent had
run against the fakes only. Which agents and spaces were used, and whether the start
came from the Mac menu, the iPad or the iPhone, was not recorded.

## Stopping agents that are only idle for long (0.10.0) on the real Mac

**Confirmed by the user** on 2026-11-30, not observed by the agent: the user reported
that stopping idle agents works. Until then it had run against the fakes only; the
shortest limit in the settings is one hour. Which limit and space were used, whether
the limit came from the settings or from `spaces.json`, and whether the note in the
menu was looked at was not recorded.

## Actions for the Shortcuts app (0.11.0) on the real Mac

Observed by the agent on 2026-11-30: the built app carries the three actions, the
entity, the enum and the three app shortcuts in `Metadata.appintents`, and the German
names in `de.lproj`. No action was run by the agent.

**Confirmed by the user** on 2026-11-30, not observed by the agent: the user reported
that the actions for the Shortcuts app work. Which of the three were run, in which
states of a space, and in which system language was not recorded.

## Dimming between two hours (0.5.4) on the real devices

**Confirmed by the user** on 2026-11-30, not observed by the agent: the user reported
that dimming works. The agent had asked about the dimming between two hours of 0.5.4,
which was the last feature without a check on a device. Which hours were set, on the
iPad or the iPhone, and whether the wake by a touch and the dimming again after a
minute were tried was not recorded.

## The desktop widget (0.12.0) on the real Mac

Observed by the agent on 2026-11-30:

- The notarized app with the widget extension starts, although it now carries the
  entitlement `com.apple.security.application-groups` with the group
  `<team id>.<bundle prefix>.kelpie`, signed with a Developer ID and without a
  provisioning profile. `pluginkit -m -p com.apple.widgetkit-extension` lists the
  widget.
- The group container exists under `~/Library/Group Containers/`, but a shell that
  does not belong to the group may not read it ("Operation not permitted"). So the
  agent could not look at `board.json`.
- The widget's views were only seen as images drawn outside of WidgetKit, in all three
  sizes, light and dark, with invented spaces.

**Confirmed by the user** on 2026-11-30, not observed by the agent: the user reported
that the widget works. With that the app does write into the shared container and the
sandboxed widget reads it. Which sizes were placed, and how quickly the widget followed
a change, was not recorded.

## The widget's buttons (0.13.0) on the real Mac

**Confirmed by the user** on 2026-11-30, not observed by the agent: the user reported
that the widget toggles. With that the whole chain works on the real Mac: a button in
the sandboxed widget runs its intent in the widget's process, the intent may write a
file into the folder `requests` of the shared group container, and the app picks it up
and toggles the space. Until then only the request's reading and writing had been
tested, and the buttons had been seen as an image drawn outside of WidgetKit. Whether a
start or a stop was tried, on which size, and whether the question before stopping a
working space was seen was not recorded.

## `hc` 0.1.23

Checked on 2026-12-02, read-only, after the user had updated `hc` from 0.1.22 to 0.1.23
(`hc --version` and `hc server status` both say 0.1.23; the binary of 0.1.22 is still
under `~/.local/share/herdr-core/versions/`).

Compared between the two binaries: `hc --help`, `hc --skill` and `--help` of `ls`, `get`,
`send`, `interrupt`, `wait`, `events` and `keys`. `hc schema` could not be compared: both
binaries print the schema of the running core (0.1.23).

- **Nothing that Kelpie uses changed in the help or the manual.** The usage lines now say
  `hc` instead of `herdr-core`. `hc ls` has a new option `--table`; `--json` is as before.
- Changes elsewhere: the manual's advice on `hc wait --children`, the environment a
  core gets when a command starts it, `TERM_PROGRAM_VERSION`, and **`keep`**: a lost
  terminal now comes back "in place", with the program's OSC 7577 resume command when it
  has one, and with a shell otherwise. Until 0.1.22 it was always a shell. `hc get`
  shows `keep: true` on a tab of a space. Not observed: a lost tab whose agent comes
  back by itself. Kelpie would list it as an agent again after the `restarted` event,
  which already triggers a refresh.

Observed live with 0.1.23:

- `hc ls --json`: `{"hidden_finished": 0, "terminals": [...]}`, 30 terminals, each with
  `address`, `agent`, `cwd`, `state`, `turn`, `where` and, for the three agents,
  `status` as a plain string (`done`, `working`). Every `where` is
  `"<space name> / <tab number>"`. Same shape as in point 1.
- `hc get <t> --json` on an agent: `pid`, `foreground` with `pid` and `name`, `status`
  as `{"app", "state"}` and `status_ms`, as before.
- `hc events --json` for 20 s: the snapshot line with `channel`, `seq` and `terminals`,
  then a `heartbeat`. No `event` line came by in that time.
- An error still arrives as `{"error": {"kind", "message", "hint"}}` (`needs_target`).
- The schema of 0.1.23 lists the same event types as point 2, the same status words,
  and for `SendResult`, `WaitResult` and `InterruptResult` the fields Kelpie decodes
  (`ended`, `reason`, `status`; `key`, `outcome`).

### `send`, `wait` and `interrupt` on a shell tab

Run on 2026-12-02 with the user's go-ahead on Voltopia's first tab (t9), a shell at its
prompt in which an agent had run before (`reported: true`, `turn: 2`, `status: null`):

| Step | Result |
|---|---|
| `hc send --json -- t9 "sleep 60"` | exit 0 after 5.2 s, `{"started":false,"status":null,"turn":2}` |
| `hc get` while it ran | `foreground.name: "sleep"`, `foreground.pid` different from `pid`, `title: "sleep 60"` |
| `hc ls` while it ran | `agent: "zsh"`, no `status` |
| `hc wait --json --timeout 5 -- t9` | exit 0, `{"ended":false,"reason":"timeout","status":null,"terminal":"t9","turn":2,"children":[],…}` |
| `hc interrupt --json -- t9` | exit 0, `{"key":"esc","outcome":"stopped"}` |

`send`, `get`, `ls` and the JSON of all three results are as with 0.1.22 (point 6), and
Kelpie's decoders fit them.

**`hc interrupt` on such a tab does nothing and still says `stopped`.** It pressed
`esc`, not `ctrl+c`: the screen shows `^[`, and `sleep` ran its full 60 s. So the key
follows `reported` (a program in this terminal once reported a status), not whether
something reports a status now, and `stopped` only says that the status is not
`working`. Whether 0.1.22 did the same is not known; point 6 did not interrupt.
Kelpie is not touched by it: it interrupts only terminals whose `status` is set and is
neither `idle` nor `done` (SPEC.md 5.3), never a shell tab.

`hc wait` on a shell that runs a plain program did not return at once but watched until
its timeout. Kelpie calls it only after an interrupt of an agent.

**Not run with 0.1.23:** `hc interrupt` and `hc wait` on a working agent, and `/exit`
through `hc send` to an agent. For these only the manual, the help and the schema were
compared.

### The iPad app did not reconnect after the cable had been pulled

Reported by the user on 2026-12-09 (0.13.1, cable pulled at the MacBook Pro): after
plugging in again the iPad app got no connection until it was force-quit and started
again. Check 5 of the acceptance (above, 2026-11-29) had passed with the cable plugged
back in at once.

Found in the code, **not observed on the device**: `DeckListener` looked at the state
of its `NWListener` only until the first `ready`. A later `failed` went unnoticed and
nothing opened the port again. Without a connection the app does not keep the screen
awake (`isIdleTimerDisabled` only while connected), so the iPad locks, the app is
suspended, and the system can take the listening socket away. That fits the report (a
restart of the app helps, a quick replug works) but the listener's state at the moment
of the failure was not read from the device.

From 0.13.2 the listener is replaced when it fails, and the port is opened anew
whenever the app becomes active without a connection (SPEC.md 6). Whether this ends the
problem on the device is for the user to confirm; if not, the next thing to read is the
Mac's `Result` number for `Connect` (3 = nobody listens) while the iPad shows
"disconnected".
