# Kelpie – Specification

Two native apps that let an iPad start and stop the Herdr spaces of a Mac over a USB cable.

This document describes what Kelpie does and why. It began as the brief the apps were
built from; the section numbers are kept, because the code and `docs/findings.md` refer
to them. `docs/findings.md` records how each fact in here was checked, and which were
observed by the developer and which were reported by the user.

## 1. Goal and scope

- A button grid on the iPad: one button per Herdr space, the color shows its state,
  one tap toggles it (start the agent, or shut it down cleanly).
- The iPad stands next to the Mac, on the cable. It is a status board and a switch
  panel, not a remote control from another room.
- Connection over the USB cable only (usbmux). The Mac need not be reachable over the
  network: no inbound access, no SSH, no Internet Sharing.
- No third-party runtime dependencies: no Homebrew, no `iproxy`, no Python, no `jq`.
- The Mac app doubles as the local control without an iPad (menu bar).

Out of scope: control over Wi-Fi/Tailscale, several Macs at once, App Store release,
Android, showing an agent's terminal on the iPad, answering an agent's questions from
the iPad.

## 2. What Kelpie relies on

### 2.1 Herdr and `hc`

The Herdr Mac app runs on herdr-core; its command line tool is `hc` (not `herdr`, which
is the older TUI). Kelpie was built against `hc` 0.1.22 and checked against 0.1.22 and 0.1.23. It uses:

| Command | Purpose |
|---|---|
| `hc ls --json` | list live terminals |
| `hc get <t> --json` | details of one terminal: foreground process, full status record, when the status last changed |
| `hc send <t> <text>` | paste text and press enter |
| `hc interrupt <t>` | press the stop key, report what happened |
| `hc wait <t>` | wait until the program stops working |
| `hc events` | follow changes live |
| `hc --version` | tell whether this is a version Kelpie was checked against |

It never uses `hc kill` or `hc rm` (see 5.3), nor `hc keys` or `hc read`.

`--json` is the default when output is piped. Errors are JSON on stderr,
`{"error":{"kind","message","hint"}}`, with exit codes 3 `not_found`, 9 `blocked`,
10 `status_mismatch`, 11 `finished`.

Behavior that the space logic depends on:

- `hc send` waits for a person's unfinished draft, up to 60 s after their last key;
  otherwise it types after about 3 s of quiet. A send takes seconds, not milliseconds.
- `hc send` refuses a program whose status is `blocked` (exit code 9) unless `--force`.
  Kelpie never passes `--force`.
- `hc send` called from inside one of hc's own terminals (`HC_TERMINAL_ID` set) wraps the
  text in `<hc from="…">…</hc>`, which a shell cannot run.
- `hc interrupt` returns `{key, outcome}`; outcome is `stopped`, `exited`,
  `still_working` or `unknown`.
- `hc wait` returns `{ended, reason, status}`. A timeout (default 180 s) is not an error
  exit but `ended: false`.

### 2.2 Shape of `hc ls --json`

Shortened real output; the tests use it as their fixture.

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
  spaces, dots and uppercase letters. The pattern is `^(.*) / (\d+)$`.
- Terminals are grouped by `where`, **not** by `cwd` (t14 and t1f show that the two
  differ). A terminal without a `where` of that form belongs to no space.
- `agent` is `"zsh"` for a shell, otherwise the detected agent (`"claude-code"`). A shell
  that runs a plain program (`sleep`, `vim`) is still listed as `"zsh"`.
- `status` exists only for agents. The words are `idle`, `working`, `done`, `blocked`
  and `error`; `hc schema` types it as a free string, so other words are possible.
  `done` is what Claude Code reports after a finished turn: the agent waits at its
  prompt. Kelpie treats `done` like `idle` everywhere.
- When an agent exits, the tab's `status` disappears and `agent` is `"zsh"` again.
- `hc ls` prints only the status word. The agent's short text (`msg`), the reason it is
  blocked (`kind`) and its `progress` are in `hc get --json`, in `status`. Claude Code
  reports `msg` while a tool runs; at other times there may be none.
- This is the shape of the `hc` command line only. The API type `Terminal` (`hc get
  --json`, `hc events`, `hc schema`) has `labels.where` instead of `where`, an object
  `status: {app, state, …}` instead of the string, and no `agent` field.
- Addresses are not purely numeric (`t1b`, `t1f`).

### 2.3 Tabs are login shells

```
t1 live, idle (turn 139)
  name: -
  parent: -
  command: /bin/zsh -l
  cwd: /Users/thorsten/htdocs/phpMyFAQ
  pid: 11139
  labels: herdr.seen=139 herdr.space=sp16a5… herdr.tab=tb361e… where=phpMyFAQ / 1
```

- Every tab is a login shell (`/bin/zsh -l`); the agent is started **inside** that shell.
- The Herdr app assigns terminals through the labels `herdr.space`/`herdr.tab` (internal
  IDs). For that reason Kelpie creates no terminals with `hc run`; it types into the
  shells that are there.

### 2.4 Starting and ending the agent

The default start command is `sandbox run claude` (Claude runs in the MaibornWolff Box).
`sandbox` is reliably available only in the interactive login shell, which is one more
reason to type the command into the tab instead of running it elsewhere.

`/exit` ends Claude Code, the shell returns to its prompt, the tab stays, and the Box
shuts down with it. This also works when the agent's input field holds a draft.

### 2.5 USB channel

The Mac reaches a TCP port that an app on the iPad listens on, through usbmux. The
direction is fixed: the Mac connects to the iPad, never the other way round. The
connection arrives on the iPad's loopback interface, so the iPad app can bind there.
A loopback listener triggers no Local Network prompt on the iPad.

### 2.6 Prototypes

`docs/prototype/` holds the three scripts the apps replaced: `space` (zsh, the space
logic), `mac_bridge.py` and `ipad_server.py`. They are kept for reference only.

## 3. Architecture

```
iPad app (SwiftUI)                          Mac app (menu bar)
  button grid                                 SpaceStore ── SpaceController ── Process ──> hc
  DeckModel                                   DeckLink
  DeckListener (TCP, loopback, port 27042)    UsbmuxTransport ── /var/run/usbmuxd
        ^                                           |
        +-------------- USB (usbmux) ---------------+
                 line-delimited JSON, bidirectional
```

One Xcode project, generated from `project.yml` with XcodeGen, and one local Swift
package that holds all logic:

| Part | Kind | Contents |
|---|---|---|
| `KelpieKit` | package target, both platforms | `hc ls` parser, space model, protocol and framing, `spaces.json`, transport protocol with the TCP implementation, German wording |
| `KelpieMacCore` | package target, macOS | `HcClient` and its implementations, `SpaceController`, hooks, `SpaceStore`, `DeckLink`, usbmux client |
| `KelpiePadCore` | package target, both platforms | `DeckListener`, `DeckModel` |
| `KelpieMac` | macOS app, macOS 14 or later | menu bar menu, settings, notifications |
| `KelpieWidget` | widget extension inside `KelpieMac` | the desktop widget |
| `KelpiePad` | iPadOS and iOS app, version 17 or later | button grid |

Everything without a user interface lives in the package, so `swift test` covers it and
the integration test can connect both cores in one process. Swift 6 language mode with
strict concurrency, no third-party packages.

## 4. Protocol

TCP stream, UTF-8, one JSON message per line (`\n`). Unknown fields and unknown `type`
values are ignored.

Mac → iPad:

```json
{"type":"hello","v":2,"host":"Mac mini","can":["interrupt"]}
{"type":"status","now":1795963500,"spaces":[{"space":"phpMyFAQ","state":"busy",
  "terminals":3,"since":1795962780,
  "agents":[{"address":"t1","agent":"claude-code","status":"working",
             "msg":"Running the test suite","progress":40,"tab":1}]}]}
{"type":"result","id":"<uuid>","ok":true,"message":"started 'sandbox run claude' in t9"}
{"type":"result","id":"<uuid>","ok":false,
  "message":"no free shell tab in 'phpMyFAQ': every shell runs a program",
  "problem":{"code":"no_free_shell",
             "message":"no free shell tab in 'phpMyFAQ': every shell runs a program"}}
```

iPad → Mac:

```json
{"type":"hello","v":2,"host":"iPad mini"}
{"type":"toggle","id":"<uuid>","space":"phpMyFAQ","force":false}
{"type":"interrupt","id":"<uuid>","space":"phpMyFAQ"}
{"type":"stop_idle","id":"<uuid>","spaces":["phpMyFAQ","phpMyFAQ-4.1"]}
{"type":"restart","id":"<uuid>","space":"phpMyFAQ","force":false}
{"type":"action","id":"<uuid>","space":"phpMyFAQ","name":"Tests"}
{"type":"start","id":"<uuid>","space":"phpMyFAQ","name":"Codex"}
```

The iPad answers the Mac's `hello` with its own; otherwise the Mac could not know the
iPad's version. The Mac's `hello` may carry `"lang":"de"` or `"lang":"en"`, the language
the iPad should show; the Mac sends `hello` again when the language is changed while
connected. The field is optional and an unknown value is ignored, so it did not need a
new protocol version. From 0.7.0 the device's `hello` may carry `"device":"pad"` or
`"device":"phone"`; the Mac's menu then names the device ("iPhone verbunden"), and
without the field, or with another value, it says iPad.

Rules:

- `state` is `off` (no agent), `idle` (all agents idle, that is, their status is `idle`
  or `done`), `busy` (at least one not idle)
  or `blocked` (at least one agent has the status `blocked` or `error`, that is, it
  cannot go on without a person; this wins over `busy`).
- An agent may carry `msg` (its own short text about what it is doing, cut to 200
  characters by the Mac), `kind` (why it is blocked: `permission`, `question` or `auth`)
  and `progress` (0 to 100). All three are optional. From 0.6.0 an agent also carries
  `tab`, the number of its tab in the space as the Herdr app shows it; the agents come
  in the order of their tabs.
- A space may carry `since`: when it entered its `state` (see 5.7), in seconds since
  1970 by the Mac's clock. `status` then carries `now`, the Mac's clock at the moment of sending.
  The iPad shows `now - since` plus the time that passed on its side since the message
  arrived, so the iPad's own clock setting does not matter. Both fields are optional
  and came with 0.4.0 without a new protocol version: an older iPad app ignores them,
  and for an older Mac app the iPad shows no time.
- A space may carry `icon`, the name of an SF Symbol from the Mac's configuration (see
  5.4). Optional, from 0.4.11, without a new protocol version.
- A space may carry `actions`, the names of its actions from the Mac's configuration
  (see 5.4) in the order to show them, and `running`, the name of the action that runs
  for it right now. Both are optional, from 0.5.0, without a new protocol version: an
  older iPad app ignores them, and an older Mac app sends none, so nothing is offered.
- `action` asks the Mac to run the action `name` of a space (see 5.3). The iPad sends
  only a name the Mac listed in that space's `actions`, and no second one while the
  space says `running` or an answer is still due. The Mac starts the command behind the
  name and answers with one `result` when it has ended, which may take up to 15
  minutes; the iPad sets no deadline for it and shows no "…" on the button, which stays
  usable. A failure carries the `problem` code `action_failed`, `action_timeout`,
  `unknown_action` or `action_running`, with the action's name in `action`. It is
  rejected like a `toggle` when `v` does not match or the iPad has not said hello. No
  entry in `can` announces it: a Mac that lists `actions` understands it.
- A space may carry `starters` (from 0.9.0): the names of the agents it can be started
  with instead of its usual one (see 5.2). `start` asks the Mac to start a space that
  is off with the agent `name`. The iPad sends only a name the Mac listed in that
  space's `starters`, only for a space that is `off`, and shows "…" like after a tap,
  until the state changes or a `result` reports a failure. A failure carries the
  `problem` code `unknown_agent` or `already_running` (each with the agent's name in
  `action`), or any code a start by tap can have. No entry in `can` announces it: a Mac
  that lists `starters` understands it, an older one lists none.
- A space may carry `typed` (from 0.5.1), those of its `actions` that are typed into a
  shell tab. For them the `result` comes when the command was typed, and the iPad's
  note says that it runs in a tab instead of that it is done. Optional; an iPad app of
  0.5.0 ignores it and calls such an action done.
- The text shown for a space comes from its leading agent: one with the status `blocked`
  or `error` first, else the first that is not idle. A space that is `blocked` because
  of an `error` is labelled „Fehler“ instead of „blockiert“; the color is the same.
- The protocol version is 2. Version 1 had neither `blocked` nor the three agent fields.
- The Mac sends `status` on every change, and at least every 2 s as a heartbeat.
- The iPad counts as disconnected when no `status` arrived for 6 s, and at once when the
  connection closes.
- A `toggle` on a space in state `busy` or `blocked` without `force:true` is rejected
  with `ok:false`.
- If `v` does not match, both sides show a version mismatch notice and toggle nothing:
  the iPad sends no `toggle`, and the Mac answers any `toggle` with `ok:false`. The Mac
  also rejects a `toggle` that arrives before the iPad's `hello`.
- The Mac's `hello` may carry `can`, a list of what it understands beyond the plain
  protocol: `interrupt` (from 0.4.5), `stop_idle` (from 0.4.6) and `restart` (from
  0.4.8). The field is
  optional and needed no new protocol version.
- `interrupt` asks the Mac to interrupt the working agents of a space and leave them
  running (see 5.3). It is answered with a `result` like a `toggle`, and rejected under
  the same conditions when `v` does not match or the iPad has not said hello. The iPad
  sends it only to a Mac whose `hello` named `interrupt` in `can`; an older Mac app
  would ignore the unknown type and never answer.
- `stop_idle` asks the Mac to stop the named spaces, each only if it is idle by then
  (see 5.3). The names are the ones the user confirmed on the iPad. It is answered with
  one `result` for all of them; a failure carries the `problem` code
  `stop_idle_partial`, whose `parts` name each `space` that could not be stopped. Like
  `interrupt`, it is sent only to a Mac whose `hello` named it in `can`.
- `restart` asks the Mac to stop a space and start it again (see 5.3). `force` means the
  same as for `toggle`, and it is rejected under the same conditions. The space passes
  through `off` on its way, so here the button's "…" ends with the `result`, not with
  the first changed state; the iPad waits for it for up to 90 s. Sent only to a Mac
  whose `hello` named it in `can`.
- A `result` with `ok:true` does not end the button's "…"; only the changed state in a
  later `status` does.
- The `message` of a `result` is always English, as are the error texts of `hc`. A
  failed `result` may also carry `problem`, which names the kind of failure so that the
  receiver can say it in the user's language: `code`, the English `message` again, and
  where they apply `terminal`, `command` (the hook), `detail` (text shown as it is: what
  `hc` or a hook said, a path, a number) and `parts` (one problem per agent that could
  not be stopped, for the code `partial`). The codes are `unknown_space`, `busy`,
  `blocked`, `in_progress`, `no_free_shell`, `still_working`, `partial`, `hc_blocked`,
  `hc_not_found`, `hc_failed`, `hc_not_runnable`, `hc_timeout`, `hc_unexpected`,
  `hook_failed`, `hook_timeout`, `config_invalid`, `version_mismatch` and `no_hello`,
  from 0.4.5 `not_interrupted` and `partial_interrupt`, from 0.4.6 `stop_idle_partial`
  (its parts carry `space`), from 0.4.8 `restart_no_prompt`, from 0.5.0 `action_failed`,
  `action_timeout`, `unknown_action` and `action_running` (each with `action`, the
  action's name; `detail` is the last line of the error output or the seconds waited).
  A receiver shows `message` when there is no `problem` or it does not know the code.
  The field came with 0.4.2 without a new protocol version.
- An agent's `msg` is shown as it comes. Everything else follows the chosen language.

## 5. Mac app

### 5.1 `HcClient`

- The protocol `HcClient` has `version()`, `listTerminals()`, `get(_:)`,
  `send(_:text:)`, `interrupt(_:)` and `wait(_:)`. There is deliberately no `kill` and no `rm`.
- `ProcessHcClient` runs `hc` through `Process` with an argument array, **never** a
  shell line, and puts `--` before the terminal and the text.
- The path to `hc` is a setting. On first launch it is the result of `command -v hc` in
  the user's login shell (`/bin/zsh -lic`), because an app started from the Finder does
  not have the shell's `PATH`. A wrong path is shown in the menu.
- `hc wait` is called with `--timeout 30`. `HC_TERMINAL_ID` is removed from the
  environment of every `hc` call (see 2.1).
- `FakeHcClient` is the in-memory implementation the tests use.
- The versions Kelpie was checked against are listed in the code (`HcVersion.tested`,
  so far 0.1.22 and 0.1.23). The Mac app reads `hc --version` at its start, when the path changes
  and every 30 minutes, because `hc` may be updated while Kelpie runs. The version is
  the first word of the first line that starts with a digit. For any other version than
  a listed one the app shows a notice (see 5.6) and works as usual: nothing is switched
  off. If `hc --version` fails or prints no version, there is no notice.

### 5.2 Starting a space (`up`)

1. If an agent already runs in the space (`agent != "zsh"`): do nothing, report success.
2. Run the space's optional `up` hook (see 5.4).
3. Determine the agent command; if it is `none`, stop here.
4. The target is the shell (`agent == "zsh"`) with the lowest tab number that sits at
   its prompt. Because `hc ls` cannot tell (see 2.2), each candidate is checked with
   `hc get <t> --json`: it is at the prompt when `foreground.pid == pid`. If there is
   none: error "no free shell tab".
5. `hc send <t> "<agent command>"`.

**Starting with another agent (from 0.9.0).** A space can have further agent commands
with a name (`agents` in 5.4). A tap, a click, a shortcut and a restart still start the
usual one (`agent`). "Starten mit" offers the named ones for a space that is off: the
same steps as `up`, with the named command in place of the usual one, so the `up` hook
runs first and the command goes to the free shell with the lowest tab number at its
prompt. The command is looked up by name in the configuration as it is then, and only
for a space that is shown and lists that name (`unknown_agent` otherwise). If an agent
runs in the space, nothing is started (`already_running`): a second agent next to a
running one is not started this way. The space is stopped as always, whatever it was
started with.

### 5.3 Stopping a space (`down`)

For every agent terminal of the space:

1. If `status` is neither `idle` nor `done`: `hc interrupt <t>`, then `hc wait <t>`. If
   the wait comes back with `ended: false`, stop with an error for this terminal and do
   not send `/exit`.
2. `hc send <t> "/exit"`, without `--force`. If `hc` refuses, report its error message;
   the space stays as it is.

Afterwards the optional `down` hook runs, but only if every agent of the space got its
`/exit`; the hook does not tear things down under an agent that could not be stopped.

Stopping a space whose agent waits for a permission works this way too (confirmed by
the user with a real agent).

**`hc kill` and `hc rm` are never used**: applied to a tab they would end the login
shell and with it the tab in the space.

A toggle is `up` when no agent runs in the space, else `down`. A second toggle for a
space while one is under way is rejected.

**Interrupt only.** A space can also be interrupted without being stopped: for every
agent that works (its status is neither `idle` nor `done`, and not `blocked` or
`error`), `hc interrupt <t>`, then `hc wait <t>`. No `/exit` is sent and no hook runs;
the agent stays and waits at its prompt. An agent that waits for a person is not
touched, because the interrupt would cancel its open question. If a wait comes back with
`ended: false`, the agent is reported as still working. A space without a working agent
is left as it is and counts as done.

**Restart.** One action instead of a stop, a wait and a start: the space is stopped as
above, including its `down` hook; then the Mac looks every 0.5 s, for up to 30 s,
whether the space has no agent left and one of its shells sits at its prompt (5.2, step
4), because the agent and its Box need a moment to end; then the space is started as in
5.2, including its `up` hook. If the stop fails, nothing is started. If no shell reaches
its prompt in time, nothing is typed anywhere and the failure says that the space was
stopped but not started again. A space that is `busy` or `blocked` is restarted only
with `force`, as for a stop. A space without an agent is simply started.

**Stop all ready spaces.** For the end of the day: every space that is shown and whose
state is `idle` is stopped as in the steps above, one after the other, including its
`down` hook. The user is asked first, with the names; only those names are stopped, and
each only if it is still `idle` when its turn comes. A space that is `busy` or
`blocked`, also one with an idle agent next to a working one, is left alone, and so are
hidden spaces. Nothing is ever interrupted or started by this. If some spaces could not
be stopped, the others are stopped all the same and the failures are reported together.

Besides the toggle there is a plain stop, used by the buttons of the notifications
(see 5.6): it is `down` when an agent runs and nothing otherwise, and it is told in
which states it may interrupt.

An action (from 0.5.0) is a named shell command of a space from `spaces.json` (see
5.4), such as "Tests" or "Restart containers". It is started from the Mac menu or from
the iPad and runs like a hook: through `/bin/zsh -lc` in the `cwd` of the space's tab
with the lowest number, with up to 15 minutes instead of a hook's 5. It has nothing to
do with the agent: it runs in any state of the space, types nothing into a terminal,
and a toggle is not held up by it. One action runs per space at a time; a second is
refused with `action_running`. The command is looked up by name when the action is
asked for, in the configuration as it is then, and only for a space that is shown
(not hidden) and lists that name; any other name runs nothing (`unknown_action`). While
it runs, the space carries its name in `running`. Its end is reported to whoever asked.
A failure (exit code other than 0, or no result in time) keeps its last lines for the
Mac menu like a failed hook's (see 5.6).

An action with `"tab": true` (from 0.5.1) is typed into a shell tab of the space
instead, where it is seen running: `hc send` with the command, to the free shell with
the highest tab number that sits at its prompt (`hc get`, as for `up`). The agent starts
in the lowest one, so the two stay apart where the space has more than one shell.
Without a shell at its prompt nothing is typed (`no_free_shell`); a terminal that runs
an agent is never typed into. The action counts as done when `hc send` returned, which
takes a few seconds: Kelpie reports that the command was typed, not how it ends, keeps
no output of it and sets no time limit. A command that keeps running occupies that
shell; while every shell of a space is occupied, its agent cannot be started.

**Stopping spaces that are only idle (from 0.10.0).** With `stopIdleAfterHours` (see
5.4) the Mac stops a space by itself once it has been `idle` for that many hours: the
same stop as a click on an idle space, `/exit` to every agent and then the `down`
hook. Off unless configured. Once a minute, while the app runs, it looks at the shown
spaces (hidden ones are left alone) and stops those whose state is `idle` and whose
`since` (see 5.7) is at least the limit ago; a space without `since` counts from the
first time this check saw it idle. It never interrupts: the stop is the one that
refuses a space that works or waits for someone, so an agent that starts to work in
the moment of the stop stays. A space that is being toggled or runs an action is
passed over. A stop that failed is not tried again for the same idle time; a failing
`down` hook leaves its note as always. The Mac was asleep or the app not running: the
check catches up when it runs again. Each stop leaves a note in the menu (see 5.6)
until the space runs again or the note is removed; no notification is posted.

### 5.4 Configuration

File `~/.config/kelpie/spaces.json`, optional. Without it, every space uses
`agent = "sandbox run claude"` and no hooks.

```json
{
  "defaults": { "agent": "sandbox run claude" },
  "prospektor": { "up": "docker compose up -d", "down": "docker compose down" },
  "download.phpmyfaq.de": { "agent": "none" },
  "sandbox": { "hidden": true },
  "phpMyFAQ": { "notifyFinished": true, "icon": "questionmark.bubble",
                "actions": [ { "name": "Tests", "run": "composer test" },
                             { "name": "Dev server", "run": "npm run dev", "tab": true } ] }
}
```

- Spaces without an entry still appear; the list always comes from `hc ls`.
- A space's own entry wins over `defaults`. Without either, the agent command from the
  app's settings applies, and if that is empty the built-in one.
- `"agent": "none"` means the space has no agent; a toggle then only runs the hooks.
- `"hidden": true` in a space's own entry keeps it out of the Mac menu and off the iPad;
  it then triggers no notifications either. Nothing changes in Herdr, and the space
  stays listed in the settings so it can be shown again. `defaults` cannot hide.
- `"notifyFinished": true` or `false` decides whether the Mac notifies when this space's
  agent finishes. A space's own entry wins over `defaults`, and `defaults` over the
  switch in the settings.
- `"icon"` in a space's own entry is the name of an SF Symbol. The iPad draws it on the
  space's button, so the space can be told by its shape as well as by its name. A text
  that cannot be a symbol's name (anything but lower-case letters, digits and dots, or
  more than 64 characters) is ignored, and so is `icon` in `defaults`. Whether the
  symbol exists is decided by the device that draws it; an unknown one shows nothing.
- `"pinned": true` in a space's own entry keeps it at the front of the Mac menu and the
  iPad's grid, whatever its state. `"order"` in a space's own entry is a whole number,
  its place among the others: lower first, and spaces without one after them by name
  (see section 6 for how the two work with "Aktive Spaces zuerst anzeigen"). Both are
  ignored in `defaults`. Anything but a whole number for `order` makes the file invalid.
- `"shortcut"` in a space's own entry is a key press that toggles the space from any
  app on the Mac (see 5.6): `{"key": "K", "keyCode": 40, "modifiers": 3}`. `keyCode` is
  the key as macOS numbers it (a virtual key code), `modifiers` the sum of 1 for ⌃, 2
  for ⌥, 4 for ⇧ and 8 for ⌘, and `key` what the settings show for the key. A shortcut
  without ⌃, ⌥ or ⌘ is ignored, and so is `shortcut` in `defaults`. It is meant to be
  recorded in the settings; an entry of another shape makes the file invalid.
- `"stopIdleAfterHours"` is a whole number of hours after which a space that is only
  idle is stopped (see 5.3). A space's own entry wins over `defaults`; `0` in a space's
  entry means never, also against `defaults`; without either nothing is stopped. A
  negative number counts as 0, anything but a whole number makes the file invalid.
- `"agents"` is a list of further agent commands, each with `name` and `run`, in the
  order to show them (see 5.2): `"agents": [{"name": "Codex", "run": "sandbox run
  codex"}]`. A space has those of `defaults` and then its own; an own one replaces the
  one of `defaults` with the same name, in its place. Names and commands are trimmed,
  one without a name or a command is dropped, of two with one name the first counts, a
  name is cut to 40 characters, and at most 8 per space are offered. `agent` is not
  touched by them, and a space with `"agent": "none"` can still have them.
- `"actions"` is a list of named commands, each with `name` and `run`, in the order to
  show them (see 5.3). A space has the actions of `defaults` and then its own; an own
  action replaces the one of `defaults` with the same name, in its place. Names and
  commands are trimmed; an action without a name or a command is dropped, of two with
  one name the first counts, a name is cut to 40 characters, and at most 12 actions per
  space are offered. `"tab": true` has the command typed into a shell tab of the space
  instead of run out of sight (see 5.3).
- Hooks run through `/bin/zsh -lc` in the `cwd` of the tab with the lowest number.
  Only hooks from this file are ever executed, never text from the iPad.
- A hook that fails (exit code other than 0, or no result within 300 s) fails the toggle.
  A failed `up` hook starts no agent. The Mac keeps the last 10 lines the hook printed
  (its error output, or its standard output if it wrote no errors; empty lines dropped,
  each line cut to 200 characters) and shows them in its menu (see 5.6).
- The file is read again whenever it changed on disk.
- The file is the only place the configuration lives; the settings window writes to it.
  A save changes only the keys `agent`, `up`, `down`, `hidden`, `notifyFinished`, `icon`, `actions`, `pinned`, `order`, `shortcut`, `agents` and `stopIdleAfterHours` of the one entry being
  edited: other entries and keys the app does not know are kept, an entry without values
  is removed. The file is rewritten with sorted keys, so hand-made formatting is lost.
  The app never overwrites a file it cannot read.
- A file that exists but is not valid JSON of this shape is an error, not "no file":
  every toggle is rejected with the reason until the file is fixed, and the menu shows it.

### 5.5 usbmux client

`UsbmuxTransport` is a direct client for the usbmuxd service of macOS, without `iproxy`:

- Unix socket `/var/run/usbmuxd`, open to the normal user.
- Messages: 16-byte header (length, version 1, type 8 = plist, tag; each UInt32 little
  endian), followed by an XML plist. `length` includes the 16 header bytes.
- Request keys: `MessageType`, `ClientVersionString`, `ProgName`, `kLibUSBMuxVersion` (3).
  Replies are `MessageType = "Result"` with `Number` and echo the request's tag. Not
  every reply has a `MessageType` (`ListDevices` answers with only `DeviceList`).
- `Listen` is answered with one `Result` (`Number == 0`); after that the socket delivers
  events. `Attached` carries a dict `Properties` with `DeviceID`, `SerialNumber` and
  `ConnectionType` (`"USB"` or `"Network"`). `Detached` carries `DeviceID` at the top level.
- `Connect` goes over a **second, new socket** per connection; the `Listen` socket stays
  open for events. `Connect` with `DeviceID` and `PortNumber` (port in network byte order,
  so 27042 is sent as 41577) turns that socket into the stream to the iPad when the result
  is `Number == 0`. Result 3 = connection refused (iPad app not listening), 2 = bad device.

Behavior: for every attached USB device the Mac tries port 27042 and retries every 2 s.
When the connection drops, it goes back to waiting. A device whose `ConnectionType` is
not `"USB"` (Wi-Fi sync) is ignored. Result 2 drops the device until it is attached again.

From 0.8.0 the Mac keeps a connection to every device that answers, not only to the
first: an iPad and an iPhone on the same Mac show the same board. Every 2 s it tries
the attached devices that have no connection yet, also while others are connected, so
a device that is plugged in later, or whose app is started later, joins. Each
connection is served on its own: it gets `hello`, every `status` and the heartbeat,
its own check of the protocol version, and the `result` of what it asked for; a device
that leaves does not disturb the others. What one device toggles, the others see with
the next `status`; the "…" of a pending toggle shows only on the device that was
tapped. A connection is told apart by its device's usbmux device id for as long as it
lasts. The Mac's menu has one line per connected device.

The transport sits behind the protocol `DeckTransport`. A second implementation speaks
plain TCP on `127.0.0.1` for the tests and the iPad simulator, which shares the Mac's
loopback interface. In the app the simulator is only tried when switched on in the
settings; from 0.8.0 it is then served next to the devices on the cable.

### 5.6 User interface

- `MenuBarExtra`, no Dock icon. The icon is filled while an iPad is connected. It is
  red when a space is `blocked`, orange when none is but one is `busy`, and otherwise in
  the menu bar's own color; hidden spaces do not count. So the Mac says that something
  needs you without the menu being open or the iPad in view.
- Menu: whether an iPad is connected, "n von m aktiv", then every space as
  "<marker> <name> – <state>: <text>", the text cut to 60 characters. The marker is a
  colored character (⚪️ off, 🟢 idle, 🟠 busy, 🔴 blocked); images in menu items did
  not appear on screen. A click toggles, with a confirmation on `busy` and `blocked`.
  On `busy` the confirmation has a second choice, "Nur unterbrechen" (see 5.3).
  Below the spaces, the submenu "Neu starten" with every space that has an agent (see
  5.3; with a confirmation on `busy` and `blocked`), and "Alle bereiten Spaces beenden …" (see 5.3), with a confirmation
  that names them; without an idle space the item is disabled. If any space has
  named agents (see 5.2), the submenu "Starten mit" lists them under the name of each
  such space that is off; it is disabled while none of them is off, and a start that
  fails is reported in an alert. If any space has
  actions (see 5.3), the submenu "Aktionen" lists them under each space's name; a click
  runs one, and a space whose action runs shows "▶ <name> …" there and in its own line,
  with its actions disabled until it has ended.
  Problems (no `hc`, failing `hc ls`, invalid `spaces.json`) are shown above the list.
  For an `hc` version Kelpie was not checked against (see 5.1), a note above the list,
  "⚠️ hc <version> ist nicht mit Kelpie geprüft"; its submenu says which version was
  checked and has "Hinweis für hc <version> ausblenden", which is remembered for that
  version only, so a later version brings the note back.
  A failed hook leaves a note above the list, "⚠️ <space>: Hook fehlgeschlagen (<time>)",
  whoever asked for the toggle (the menu, the iPad, a notification). Its submenu shows
  the hook's command and the lines it printed last, cut to 100 characters, with "Ausgabe
  kopieren" for the uncut text and "Hinweis entfernen". One note per space; it goes when
  the space is toggled with success, and it is not kept across a restart of the app.
  A space stopped for being idle too long (see 5.3) leaves the note "💤 <space>: nach
  <n> h ohne Arbeit beendet (<time>)" with "Hinweis entfernen"; it goes when the space
  runs again, and it is not kept across a restart of the app.
  A failed action leaves the same kind of note, "⚠️ <space>: „<name>“ fehlgeschlagen
  (<time>)", one per action; it goes when that action runs with success. An action
  started from the menu that fails is also reported in an alert.
  A toggle that failed is reported in an alert, and like a failing `hc ls` in the
  chosen language where Kelpie knows the kind of failure (see section 4); what `hc` or
  a hook said itself is quoted as it is.
- A shortcut that works in every app opens the menu, and closes it when it is open;
  the spaces are then chosen with the arrow keys and the return key. There is none
  until one is recorded in the settings: "Aufnehmen …" takes the next key press (esc
  gives up), and the key needs ⌃, ⌥ or ⌘ with it. It is registered with the system's
  hot key service (Carbon `RegisterEventHotKey`), which needs no Accessibility
  permission; if macOS refuses it, usually because another app holds it, the settings
  say so. `MenuBarExtra` cannot open its menu from code, so the app clicks its own item
  in the menu bar. The shortcut toggles no space by itself.
- A space can have a shortcut of its own (`shortcut` in 5.4, recorded in the settings
  under "Spaces" in the same way, in force once the entry is saved). Pressed in any
  app, it does what a click on the space in the menu does: a space that is off starts,
  an idle one stops, and before stopping one that works or waits for you the same
  question appears; a failed toggle is reported in the same alert. Nothing else shows
  that the key was taken; the menu bar icon follows the space's state as always. It
  does nothing while the space is hidden, not in `hc ls`, already being toggled, or
  while a question of the app is open. The settings do not save a shortcut that
  another space or the menu already has. All shortcuts are registered again when one
  changes, the spaces' in the order of their names, and `spaces.json` is looked at
  every 5 seconds for shortcuts changed by hand; a space whose shortcut macOS refused
  says so in its settings. The demo mode registers no shortcuts of spaces.
- Settings, tab "Allgemein" ("General"): language, path to `hc` with the version found
  there (and, whether or not the note in the menu was dismissed, that Kelpie was not
  checked with it), agent command, the shortcut that opens the menu, launch
  at login (`SMAppService`), "Aktive Spaces zuerst anzeigen", notifications, the
  simulator switch, and a line with version, git commit and copyright.
- Language: German, English, or the same as the system (the default: German if the
  system's first language is German, else English). It applies at once to the menu, the
  settings, notifications and alerts, and to a connected iPad. This document quotes the
  German texts; each has an English counterpart.
- Notifications (`UserNotifications`), each with its own switch: when a space becomes
  `blocked` (on by default), and when a space goes from `busy` to `idle`, that is, its
  agent finished (off by default; a space can decide differently, see 5.4). Only a
  change between two consecutive lists counts;
  the first list after a start reports nothing. One notification per space, a newer one
  replaces the older. macOS asks for permission when a switch is on.
- Quiet hours ("Ruhezeit: keine Mitteilungen", off by default): between two times of
  the day, 22:00 to 7:00 unless changed, neither of the two notifications is posted,
  every day. The start belongs to the span, the end does not; a start later than the end
  runs over midnight, and equal times mean no quiet hours. What happened in that time is
  not posted afterwards. The menu bar icon, the menu and the iPad (including its tone)
  are not affected, and neither is the notification about a stop that failed, since it
  answers a button the user pressed.
- Each of the two notifications has a button that stops the space: "Agent beenden" under
  "needs you", "Beenden" under "finished". The button stops and never starts: if no
  agent runs any more, nothing happens. It may be pressed long after the notification
  appeared, so it interrupts an agent only in the case it was shown for: the button
  under "needs you" stops a space that is still `blocked` without asking again, since
  pressing it is the confirmation. A space that is `busy` by then is left alone, and so
  is a space that is `busy` or `blocked` when the button under "finished" is pressed. A
  stop that is refused or fails is reported in a further notification, in the chosen
  language (see section 4). A click on the notification itself does nothing.
- Update notice ("Nach neuen Versionen suchen", off by default): while switched on, the
  app asks `https://api.github.com/repos/thorsten/Kelpie/releases/latest` at most once
  in 24 hours (it looks every hour whether a request is due; a failed request counts as
  asked) and on "Jetzt suchen" in the settings. The request carries no cookies and
  nothing about the user or the Mac; its `User-Agent` is `Kelpie`. Only `tag_name` is
  read from the answer, without its `v`, and only if it consists of digits and dots and
  the release is neither a draft nor a pre-release. If that version is newer than the
  app (compared group by group as numbers), the menu shows "Kelpie x ist verfügbar"
  with a submenu: open the release page, or hide the note for that version. The page's
  address is built from the version and never taken from the answer. Nothing is
  downloaded or installed. This is the only request Kelpie sends to the network; with
  the switch off there is none. The iPad app sends none at all.
- Settings, tab "Spaces": a form for `spaces.json` (see 5.4). The list shows "Vorgabe für
  alle" (the entry `defaults`), every space of the current `hc ls`, and under "Nicht
  aktiv" the entries whose space is not in `hc ls` right now. Per entry: the agent
  (use the default, own command, or no agent), the `up` hook, the `down` hook, whether
  to notify when the agent finishes (default, yes, no), after how many hours of being
  only ready it is stopped (default, never, 1 to 24 hours), its named agents, its actions (name, command and
  "im Tab" per line), and for a space its symbol
  (with a preview, and a hint when this Mac knows no symbol of that name), "Vorn
  anpinnen" with the field "Platz" for its `order`, "Schalten mit" for its shortcut, and the switch
  "In Kelpie ausblenden". A pinned space has a pin in the list. The Mac menu does not show the symbol, because images in its
  items do not appear (see above). "Konfigurationsdatei öffnen" stays for
  editing by hand.
- No App Sandbox (the app runs `hc` and opens `/var/run/usbmuxd`), Hardened Runtime on.
  The app's one entitlement is the app group it shares with its widget (see 5.9).

### 5.7 Status source

`hc ls --json` is the only source of the space list. It is polled, and `status` is sent
only when the list changed.

After each `hc ls`, the Mac runs `hc get <t> --json` once per agent terminal (never for
shells) to learn `msg`, `kind`, `progress` and `status_ms` (see 2.2). It takes them only if the
`status.state` of `hc get` equals the status `hc ls` reported; otherwise the text would
belong to another moment. A failing `hc get` costs only the text.

The same `hc get` has `status_ms`, the time the agent's status word last changed (see
`docs/findings.md`). From it the Mac works out since when a space has its state and
sends that as `since` (see section 4):

- `blocked`: the earliest time among the agents that need a person.
- `busy`: the earliest time among the agents that are not idle.
- `idle`: the latest time among all agents, that is, when the last one came to rest.
- `off` has no time. Neither has a state for which one of those agents gave no time.

A space that stays in its state keeps the time it has, so the time does not jump when a
second agent starts or finishes. Where `hc` gave no time, the Mac uses the time of the
`hc ls` that first showed the space in its state; in the first list after the app's
start there is then no time, because the change was not seen. The times are kept in
memory only.

`hc events` is used as a trigger, not as a data source: its first line is a snapshot,
then come JSON-RPC notifications (`"method":"event"` with `params.type`,
`params.terminal`, `params.seq`; `"heartbeat"` every 15 s). The event data is in the API
shape and partial, and it has no `agent` field, so the space list is not rebuilt from it.
Instead:

- Every `event` line of type `created`, `finished`, `removed`, `lost`, `restarted`,
  `status` or `labels` triggers an immediate `hc ls --json` (coalesced, at most one
  running at a time). Other types and `heartbeat` trigger nothing.
- While the event stream is alive (a line within the last 20 s), the poll interval is
  5 s; otherwise 1 s. If `hc events` exits or goes silent, it is restarted after 5 s.

Before the list is shown or sent, hidden spaces are removed and, with "Aktive Spaces
zuerst anzeigen", the rest is grouped by state (see section 6).

### 5.8 Actions for the Shortcuts app

From 0.11.0 the Mac app offers three actions (App Intents) to the Shortcuts app, and
with that to automations and Spotlight. The system starts
the app for them when it does not run. All three act on the spaces Kelpie shows; a
hidden space and one that is not in `hc ls` are unknown to them.

- "Space starten" ("Start Space"), with a space: starts the space's usual agent like a
  click on a space that is off, `up` hook included. A space where an agent runs is left
  as it is and the action succeeds; it never stops anything.
- "Space stoppen" ("Stop Space"), with a space: stops a space that is `idle`, `down`
  hook included. A space that is off is left as it is and the action succeeds. A space
  that is `busy` or `blocked` is refused with the same reason a tap without
  confirmation gets: nobody is there to confirm, and the action has no way to force it.
- "Spaces suchen" ("Find Spaces"), with a state ("mich brauchen", "arbeiten", "bereit
  sind", "aus sind", "es gibt"; the first is the default): returns the matching spaces,
  each with its name and its state as a word. It changes nothing.

A failure ends the shortcut with the reason in the app's language (section 4's
problems). The list of spaces is read anew for every action. The three are also
registered as app shortcuts, with one spoken phrase each. The names and descriptions
of the actions are read by the system at build time and follow the system's language,
not the app's setting; they live in `KelpieMac/<language>.lproj/Localizable.strings`
and `AppShortcuts.strings`.

### 5.9 Desktop widget

From 0.12.0 the Mac app carries a WidgetKit extension (`KelpieWidget`) with one widget,
"Kelpie", in three sizes. It shows what the menu shows; from 0.13.0 the medium and the
large size can also toggle a space.

- Small: one line per state that occurs among the running spaces, what needs you
  first ("3 brauchen dich", "2 arbeiten", "3 bereit"), or "Alle Spaces sind aus".
- Medium: the same, and next to it the first 4 spaces of the menu's list, each with a
  dot in the colour of its state, and "und <n> weitere".
- Large: the counts in one line and the first 12 spaces, each with its state in a
  word.
- Every size says when the list is from ("Stand <time>"), and "Kelpie läuft nicht"
  once the app has quit. Before the app ever wrote a list, the widget asks to start it.

The widget runs in the App Sandbox, as every widget must, and reads a single file: the
Mac app writes `board.json` into the container of an app group both belong to
(`<team id>.<bundle prefix>.kelpie`, named in both Info.plists under `KelpieAppGroup`).
The file holds the shown spaces in the menu's order with name, state and whether the
state is an error, the app's language, the time and whether the app runs. It holds no
text of an agent, so it changes only when a state, the order or the language does.
The app writes it on such a change and when it quits, and then asks the system to draw
the widget anew; the widget also reads the file again every 15 minutes. The system
decides when it really redraws, so the widget can lag behind the menu. A build without
a development team has no such container: it writes nothing and its widget stays
empty.

From 0.13.0 every space listed in the medium and the large size has a small button at
the end of its line: a triangle to start a space that is off, a square to stop any
other. The buttons are there only while the app runs. A press runs in the widget's
sandbox, where `hc` is out of reach, so it only leaves a request: a file in the folder
`requests` next to `board.json`, with the space's name, "start" or "stop" and the
time. The app looks into that folder twice a second, takes every request out and does
what a click on the space in its menu does, with the same question before a space that
works or waits for you is stopped and the same alert when the toggle fails. Because
the widget may show an older list than the menu, the request says what was meant: a
"start" for a space that already runs and a "stop" for one that is off do nothing. A
request older than 20 seconds is dropped, and so is every request found when the app
starts, so a press from a time when the app did not run never acts later. A request
for a space that is hidden, gone or being toggled, or one that arrives while a
question of the app is open, is dropped as well. The widget gets no answer; it shows
the new state when the app writes it. The demo mode writes nothing either. The widget's name and description in the
gallery follow the system's language (`KelpieWidget/<language>.lproj`); what it shows
follows the app's.

## 6. iPad app

- `DeckListener`: `NWListener` on port 27042, **loopback only**. Exactly one connection;
  a new one replaces the old one.
- From 0.13.2 the listener keeps its port open on its own. Without a connection the
  screen is not kept awake, so the iPad locks and the app is suspended; the system may
  then close the port. When the `NWListener` reports `failed` or `waiting`, it is
  replaced by a new one on the same port, every 2 s until that works; the header shows
  the reason meanwhile. And whenever the app becomes active without a connection, the
  port is opened anew, because a port that was closed without notice cannot be told
  from an open one. Open connections are not touched by either.
- From 0.7.0 the same app runs on an iPhone on the cable (device families iPhone and
  iPad; on the iPhone portrait and both landscapes). Held upright (compact width,
  regular height) it shows one column of buttons as wide as the screen and 84 points
  high at least instead of 110; in landscape it shows the adaptive grid. Everything
  else is the same app: the menu, the long press, the sheet of agents, dimming, the
  tone. From 0.8.0 the Mac serves an iPad and an iPhone side by side (see 5.5); the app
  itself knows nothing of the other device.
- Button grid with `LazyVGrid`, adaptive, for iPad mini in portrait and landscape.
  Colors: gray `off`, green `idle`, orange `busy`, red `blocked`. The state is shown as
  text as well, not only as color. Above the state, in small type and at most two lines,
  the agent's `msg`; for a blocked agent without `msg` a sentence derived from `kind`
  („wartet auf eine Erlaubnis“, „wartet auf eine Antwort“, „wartet auf eine Anmeldung“),
  for an error „meldet einen Fehler“. If the leading agent reports `progress`, a thin
  bar along the bottom edge of the button shows it.
- Next to the state, for how long the space has been in it: „blockiert · 4 min“,
  "working · 1 h 5 min", in at most two units (min, h, and T or d for days). Not for
  `off`, not in the first minute, not while disconnected, and not when the Mac sent no
  `since` (see 5.7). The line is redrawn every 10 s.
- A tap sends `toggle`; the button shows "…" until the state changes or a `result` with
  `ok:false` arrives (then the error is shown as a banner, in the chosen language when
  the `result` carries a `problem` the app knows, else as the English `message`).
  Timeout 30 s.
- A tap on `busy` or `blocked` asks for confirmation and only then sends `force:true`.
  On `busy` the confirmation has a second choice, "Nur unterbrechen" ("Interrupt
  only"), which sends `interrupt` instead; the button shows "…" until the state changes,
  as after a toggle. The choice is there only when the Mac's `hello` said it can.
- A space's `icon`, if it has one and this iPadOS knows the symbol, is drawn in the top
  right corner of its button.
- A space with more than one agent shows their number in the top right corner of its
  button, left of the symbol. A long press on such a button offers "Agents anzeigen"
  ("Show agents"): a sheet with the space's name as its title lists every agent in the
  order of its tab, each with a dot in the colour of its own state (by the rule of
  section 4, applied to the one agent), the agent's name, "Tab <n>" if the Mac sent
  `tab`, its state in a word with its `progress`, and its `msg` or, for a blocked one
  without `msg`, what it waits for. The list follows every `status` while it is open,
  says so when the Mac is not connected, and toggles nothing. "Fertig" closes it. A
  space with one agent has no such entry, since its button says the same.
- A long press on the button of a space that has an agent opens a menu with "Neu
  starten" ("Restart", see 5.3), with a confirmation on `busy` and `blocked` that sends
  `force:true`. Only when the Mac's `hello` said it can.
- For a space that is off and has `starters`, the same menu lists them under "Starten
  mit" (see 5.2). A tap sends `start`; the button shows "…" as after a tap on it.
- The same menu lists the space's actions under "Aktionen" (see 5.3), for a space in any
  state. A tap sends `action`; there is no confirmation, since opening the menu and
  choosing are two touches already. While an action runs, the button shows "▶ <name> …"
  above the agent's text and the menu's actions are disabled; the button itself keeps
  working. When the Mac reports the end, a green note "<space>: „<name>“ ist fertig."
  appears above the grid for 6 s (it can be closed earlier), or on failure the red
  banner with the reason, which stays until closed. If the connection ends first, no
  result is shown; the Mac keeps a failure's output. An action that is typed into a tab
  has a terminal as its sign in the menu instead of a play triangle, and its note reads
  "<space>: „<name>“ läuft in einem Tab."
- A button pulses with a white border for 6 s when its space becomes `blocked` or goes
  from `busy` to `idle`. Changes that happened while disconnected do not count: the
  first `status` of a connection triggers nothing. Can be turned off in the menu. The
  iPad derives this from consecutive `status` messages.
- A short tone of two notes when a space becomes `blocked`, by the same rule as the
  pulse: one tone per `status`, however many spaces changed, and none for the first
  `status` of a connection. Off by default, switched on in the menu; switching it on
  plays the tone once. The tone is computed in the app (no sound file), follows the
  iPad's silent mode and does not stop other audio. There is no tone when an agent
  finishes.
- Header: connection state, Mac name from `hello`, "n von m aktiv".
- Disconnected: buttons grayed out, last known state stays visible.
- The screen stays awake while connected (`isIdleTimerDisabled`); can be turned off.
- The screen can dim when nothing happens, for a board that stands in a room at night:
  off by default, in the menu "nie", after 5 minutes, 15 minutes or 1 hour. Nothing
  happens as long as no space changes its state and nobody touches the screen; a new
  `msg` under the same state does not count, so long work dims too. The app then turns
  the iPad's brightness down to 5 % (a darker setting stays) and lays a dark veil over
  the grid. A change of state, a new connection or a touch brings the old brightness
  back. The first touch on the dimmed screen only wakes it and reaches no button. The
  brightness is also given back when the connection is lost and when the app leaves the
  foreground.
- The screen can also stay dimmed between two hours of the day, every day: off by
  default, in the menu "Immer abdunkeln ab" with a full hour and "… bis" with another
  (7:00 until chosen otherwise); a span whose start is later than its end runs over
  midnight, and equal hours mean no span. The iPad's own clock counts. Within the span
  the screen is dimmed in the same way whatever the spaces do: a change of state does
  not wake it, and the tone, if switched on, still plays. A touch wakes it as above,
  and it dims again 60 seconds after the last touch. Outside the span the rule above
  applies alone. This too only happens while connected and in the foreground.
- Order: as delivered by the Mac. There the spaces are sorted alphabetically,
  case-insensitive, and with the setting "Aktive Spaces zuerst anzeigen" (on by default)
  grouped by state first: `blocked`, `busy`, `idle`, then `off`. From 0.5.2 a space can
  be pinned and given a place (see 5.4): pinned spaces come before all others and are
  not grouped by state, so they keep their spot; among the pinned ones, and within a
  state group of the others (or the whole rest when the setting is off), a lower `order`
  comes first and spaces without one follow by name. Hidden spaces are not
  sent. The same list is the Mac menu. Buttons animate to their new place.
- The app warns before its development profile expires (see section 8). It reads the
  expiry date from its own `embedded.mobileprovision` and shows a notice above the grid
  from 14 days before, or from 2 days before for a profile that lasts less than 60 days
  (the week-long one of a free developer account). The notice says the date and that the
  app has to be installed again from the Mac. Closing it hides it until the next day. A
  build without an embedded profile (the simulator) never warns. The "…" menu shows the
  date at all times ("Installiert bis …").
- The "…" menu holds the three switches, the two choices for dimming, "Alle bereiten Spaces beenden …" (see 5.3;
  with a confirmation that names them, sends `stop_idle`, and every space meant shows
  "…" until its state changes; only when the Mac's `hello` said it can) and a line with version, git commit and copyright.
- The language is the one the Mac sent in `hello`. The iPad remembers it; before its
  first connection it uses the system language, by the same rule as the Mac. There is
  no language switch on the iPad itself. German labels: „aus“, „bereit“, „arbeitet“,
  „blockiert“, „Fehler“, „Mac verbunden“, „Mac nicht verbunden“, „n von m aktiv“;
  English: "off", "ready", "working", "blocked", "Error", "Mac connected", "Mac not
  connected", "n of m active". Dark mode always.

## 7. Security

- The iPad listener binds to loopback only and is not reachable over Wi-Fi.
- The Mac toggles only spaces that occur in the current `hc ls`. Everything else: `ok:false`.
- Text from the iPad never reaches a shell line. Only the configured agent command or
  `/exit` is passed to `hc send`, and only hooks from `spaces.json` on the Mac are run.
- Kelpie cannot end a program or remove a terminal: `HcClient` has no such call.
- Nothing listens on the network. The only outgoing request is the Mac app's check for
  a newer version (5.6), off by default; what it gets back is used as a version number
  and nothing else.
- Kelpie never forces a send into a blocked program.
- An `interrupt` from the iPad carries only the name of a space, like a `toggle`, and
  presses the stop key of agents that work; it types nothing.
- A `restart` from the iPad carries only the name of a space and `force`. What is typed
  is `/exit` and the agent command configured on the Mac, as for two toggles.
- A `start` from the iPad carries only the names of a space and of an agent. The Mac
  compares the name with those in its configuration for that space and types the
  command written there; text from the iPad is never part of what is typed.
- An `action` from the iPad carries only the names of a space and of an action. The Mac
  compares the name with those in its configuration for that space and runs the command
  written there; text from the iPad is never part of what is run. The command and what
  it printed stay on the Mac: a failure sends the action's name and the last line of
  its error output. For an action with `"tab": true` the same command is passed to
  `hc send`, to a shell at its prompt; like the agent command it comes from the Mac's
  configuration only.
- A `stop_idle` from the iPad carries only names of spaces. Each is treated like a
  `toggle` without `force` that can only stop: unknown and hidden names are ignored.
- Messages over 64 KB and invalid JSON close the connection.
- What crosses the cable: space names, their symbols' names, the names of their actions, states and since when, terminal addresses, agent
  names, and the agents' short texts and progress. No terminal contents. Of a failed
  hook only its command and the last line of its error output cross (in `problem`); the
  other lines it printed stay on the Mac.

## 8. Tests, build and release

All tests are in the package and use Swift Testing. None calls the real `hc` or opens
`/var/run/usbmuxd`.

- `KelpieKitTests`: the `hc ls` parser with the fixture from 2.2 (6 spaces, tab numbers,
  names with spaces and dots), state derivation including unknown status words, protocol
  and framing (split and concatenated lines, oversized message, invalid JSON),
  `spaces.json` (defaults, overrides, `agent: none`, `hidden`, `icon`, `actions`, `pinned`, `order`, `shortcut`, `agents`, missing file), ordering
  (by state, pinned first, own order),
  `actions` and `running` in `status` and the message `action`, `starters` and the message `start`,
  the changes worth a notification, the wording in both languages, an agent's own state, words and tab, the language in
  `hello`, `can` in `hello` and the messages `interrupt`, `stop_idle` and `restart`, `since` and `now`, the wording of a time span, `problem` in a `result` and
  the words for every kind of problem in both languages.
- `KelpieMacCoreTests`: stopping idle spaces (the limit from the space and from
  `defaults`, only at the limit, never a working or blocked space, not twice for the
  same idle time, counting from the first look without a time), the update check (reading the answer, drafts and pre-releases,
  comparing versions, once a day, the release page's address), the quiet hours (within a day, over midnight, equal ends, time
  zone), the space logic against `FakeHcClient` (`up` picks the lowest
  free shell at its prompt and sends exactly the agent command; `down` on `idle` sends
  only `/exit`, otherwise `interrupt`, `wait`, `/exit`; unknown space, `busy` and
  `blocked` without `force` are rejected; an interrupt sends no `/exit`, runs no hook
  and leaves idle and blocked agents alone; a restart stops and starts with both hooks,
  and starts nothing after a failed stop or without a shell at its prompt; a stop never
  starts an agent and interrupts
  only in the states it was allowed for; no path can call `kill` or `rm`), which
  problem each error becomes, hooks, the lines kept of a failed hook and how long the
  note stays, actions (the command comes from the configuration, an unknown name runs
  nothing, one at a time per space, `running`, the note of a failure, typing into the
  highest free shell at its prompt and nothing without one), stopping all idle spaces (only the named, shown and still idle ones),
  writing `spaces.json`, the shortcut (how it is shown, that it needs a modifier, how
  it is stored), the version in the output of `hc --version`, the event line
  parser, since when a space has its state (from
  `status_ms` and from the Mac's own stamps), and
  the usbmux client against a fake usbmuxd on a temporary socket (also several devices
  at once: only those without a connection are tried).
- `KelpiePadCoreTests`: `DeckModel` against an in-memory connection (pending toggles,
  both deadlines, version mismatch, replaced connection, an interrupt only for a Mac
  that can, stop all with one request for several spaces, a restart that waits for the
  result, invalid input, a known and an
  unknown problem in the banner, flashing, the
  time in a state with a clock that differs from the Mac's, going quiet and waking for
  the dimming (when nothing happens, and within set hours whatever happens), the dates in a provisioning profile and when the app warns, what is reported for the
  tone, the tone as a WAV file).
- `KelpieIntegrationTests`: the Mac core and the iPad core connected over TCP on
  `127.0.0.1` with a fake `hc`: a toggle from the iPad to `hc` and the status back,
  `force`, an interrupt that leaves the agent running, stop all and a restart from the
  iPad, disconnect detection and
  reconnecting.
- `KelpiePadUITests` (from 2026-11-30): the board through the app's real user interface
  in an iPhone or iPad simulator (XCUITest). The test plays the Mac over loopback, on a
  port of its own that a Debug build takes from `KELPIE_PORT`: every space with its
  state and text in German and in English, the device's own `hello`, one column on an
  upright iPhone and a grid elsewhere, a tap that sends `toggle` and the button
  following the new state, the question before stopping a working space and "Nur
  unterbrechen", a refusal shown in the user's language, the long press with the other
  agents and the actions (`start` and `action` by name, the note of a finished action),
  the list of agents with tab, state and text, and the notice when the Mac is gone.
  They are not part of `swift test`; CI runs them in a job of its own, in whatever
  iPhone simulator its image has. The Mac app's menu and settings
  have no such tests, on purpose: XCUITest on the Mac needs Automation Mode, takes over
  the pointer while it runs and quits a running Kelpie with the same bundle id.

Build:

```bash
xcodegen generate
swift test --package-path KelpieKit
xcodebuild -scheme KelpieMac -destination 'platform=macOS' build test
xcodebuild -scheme KelpiePad -destination 'generic/platform=iOS' build
```

GitHub Actions runs the same on every push to `main` and on pull requests
(`.github/workflows/ci.yml`), without signing.

Signing is automatic. `DEVELOPMENT_TEAM` and the bundle ID prefix come from
`Config/Local.xcconfig`, which is not checked in; without it the Mac app is signed to
run locally. Every build is stamped with its git commit (`Scripts/stamp-commit.sh`).

- iPad: built for the device and installed with `xcrun devicectl device install app`.
  The iPad needs Developer Mode and is registered in the developer account by the first
  build. The app carries a development profile, which expires and then needs a reinstall;
  the app says so ahead of time (see section 6).
- Mac: `Scripts/release-mac.sh` builds Release, signs with Developer ID, has Apple
  notarize the app and staples the ticket. Without notarization Gatekeeper rejects the
  app on any Mac other than the one it was built on.

Acceptance on the device, run with the user on the space `Voltopia` on 2026-11-29; all
six passed:

1. Plug in the iPad: both sides show "connected" within 5 s.
2. All spaces of `hc ls` appear with the right colors.
3. Tap `Voltopia`: the agent starts in the first tab, the button turns green.
4. Tap again: the agent ends, the shell tab stays, the button turns gray.
5. Pull the cable: the iPad shows "disconnected"; plug it back in: it reconnects by itself.
6. Quit and relaunch the Mac app: the iPad reconnects without restarting the iPad app.

## 9. Questions that were open, and their answers

The brief listed eight points to clarify before or while building. All are answered;
`docs/findings.md` has the evidence.

| # | Question | Answer | Where it went |
|---|---|---|---|
| 1 | Which `status` values exist besides `idle`? | `idle`, `working`, `done`, `blocked`, `error`; a free string | 2.2, 4 |
| 2 | Is `hc events` usable as the push source? | As a trigger for `hc ls`, not as a data source | 5.7 |
| 3 | Do usbmux connections arrive on loopback on the iPad? | Yes | 2.5, 6 |
| 4 | Does a loopback listener trigger the Local Network prompt? | No | 2.5 |
| 5 | Does `/exit` end Claude Code cleanly in the Box, and does the Box shut down? | Yes to both | 2.4 |
| 6 | Can a shell at the prompt be told from one that runs a program? | Not from `hc ls`, but from `hc get` | 5.2 |
| 7 | Does `/exit` work when the input field holds a draft? | Yes; no key press is sent first | 2.4 |
| 8 | May a non-notarized app launch on the target Mac? | No; the Mac app is notarized | 8 |
