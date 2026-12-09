# Changelog

## 0.13.2 – 2026-12-09

### Fixed

- **The iPad and iPhone app finds the Mac again after the cable was out for a while.**
  Without a connection the device may lock, and the system can then close the port the
  app waits on. The app did not notice and had to be quit and started again. Now it
  opens the port again when it is lost, and anew whenever it comes to the front without
  a connection.

Only the app for iPad and iPhone changed; it works with the Mac app as before.

## 0.13.1 – 2026-12-02

### Changed

- **`hc` 0.1.23 counts as checked.** What Kelpie reads from `hc` (`ls`, `get`, `events`
  and the version) was compared with 0.1.23 on the real Mac and is unchanged, so the
  note "hc 0.1.23 was not checked with Kelpie" no longer appears. `send`, `wait` and
  `interrupt` were tried on a shell tab; on a working agent they were compared in the
  manual and the schema only (docs/findings.md).

Only the Mac app changed; the app for iPad and iPhone of 0.9.0 or later works with it
unchanged.

## 0.13.0 – 2026-11-30

### Added

- **The widget toggles.** In the medium and the large size of the Mac's widget every
  space has a small button: a triangle starts a space that is off, a square stops one
  that runs. It does what a click in the menu does, including the question before a
  space that works or waits for you is stopped. The buttons are there only while
  Kelpie runs, and a press that the app does not pick up within 20 seconds is dropped.

Only the Mac app and its widget changed; the app for iPad and iPhone of 0.9.0 or later
works with it unchanged.

## 0.12.0 – 2026-11-30

### Added

- **A widget for the Mac's desktop.** The Mac app brings the widget "Kelpie" in three
  sizes. The small one counts the spaces that need you, work and are ready; the medium
  one adds the first spaces of the menu's list, the large one shows up to twelve with
  their state. It says when its list is from and when Kelpie is not running. The
  widget shows and toggles nothing; macOS decides how quickly it follows a change.

Only the Mac app changed; the app for iPad and iPhone of 0.9.0 or later works with it
unchanged. The Mac app now has one entitlement, the app group it shares with its
widget; the widget itself runs in the sandbox and reads one file.

## 0.11.0 – 2026-11-30

### Added

- **Actions for the Shortcuts app.** The Mac app offers "Start Space", "Stop Space" and
  "Find Spaces" to the Shortcuts app, and with that to automations and Spotlight.
  "Start Space" never stops a space, and "Stop Space" only stops one that is ready: a
  space that works or waits for you is refused, since nobody is there to confirm.
  "Find Spaces" returns the spaces in a state, by default those that need you, and
  changes nothing. The actions' names follow the system's language.

Only the Mac app changed; the app for iPad and iPhone of 0.9.0 or 0.10.0 works with it
unchanged.

## 0.10.0 – 2026-11-30

### Added

- **Stop agents that are only ready for long.** In the Mac's settings under "Spaces" a
  space, or the default for all, can get a limit ("Stop the agent when it is only
  ready": after 1, 2, 4, 8, 12 or 24 hours). A space that has been ready for that long
  without working is stopped as after a click, including its `down` hook, and the menu
  notes it. An agent that works or waits for you is never stopped. Off unless set; in
  `spaces.json` it is `"stopIdleAfterHours": 4`, and `0` exempts a space from the
  default. Kelpie checks once a minute while the Mac app runs.

Only the Mac app changed; the app for iPad and iPhone of 0.9.0 works with it unchanged.

## 0.9.0 – 2026-11-30

### Added

- **Several agent commands per space.** A space can have further agent commands with a
  name, for example "Codex" next to the usual Claude: in the Mac's settings under
  "Spaces" ("Further agents"), or as `"agents": [{"name": "Codex", "run": "sandbox run
  codex"}]` in `spaces.json`. A tap still starts the usual agent. A space that is off
  can be started with one of the others: in the Mac menu under "Start with", on the
  iPad or iPhone with a long press on its button. The `up` hook runs as always, and the
  device only ever sends the name. Agents in `defaults` are offered for every space.

Both apps changed, and the protocol version is still 2. With an app of 0.8.0 or earlier
on the device, the Mac menu offers the agents and the device does not.

## 0.8.0 – 2026-11-30

### Added

- **iPad and iPhone at the same time.** The Mac now serves every device on the cable
  that runs the app, not only the first: an iPad and an iPhone show the same board
  side by side, and either can toggle. A device that is plugged in later joins within
  a few seconds; one that leaves does not disturb the other. The Mac's menu has a line
  per connected device.

### Changed

- With "Also connect to the simulator" switched on, the simulator is served next to
  the devices on the cable; until now a device on the cable came first.

Only the Mac app changed; the app for iPad and iPhone of 0.7.0 or 0.7.1 works with it
unchanged.

## 0.7.1 – 2026-11-30

### Changed

- **The Mac app's texts speak of iPad or iPhone.** The explanations in the settings
  said "iPad" where the iPhone is meant as well since 0.7.0. The switch for development
  is now called "Also connect to the simulator". Two notices that both apps share no
  longer name the iPad either: the one about protocol versions that do not match, and
  the one about a device that has not said hello yet.

Nothing else changed; the app for iPad and iPhone of 0.7.0 works with it unchanged.

## 0.7.0 – 2026-11-30

### Added

- **The board on an iPhone.** The iPad app now also runs on an iPhone on the cable.
  Held upright it shows the spaces in one column of wide buttons, in landscape the
  grid; everything else is the same as on the iPad. The Mac's menu says which kind of
  device is connected. The Mac still serves one device at a time.

Both apps changed, and the protocol version is still 2.

## 0.6.0 – 2026-11-30

### Added

- **All agents of a space on the iPad.** A space with more than one agent shows their
  number on its button. A long press offers "Show agents": a sheet lists every agent
  with its tab, its state, its progress and its own short text, or what it waits for.
  Until now the button spoke only for the one agent the space's state comes from. The
  list follows the Mac while it is open and toggles nothing.

Both apps changed, and the protocol version is still 2: the Mac now sends each agent's
tab number. With a Mac app before 0.6.0 the list works too, without the tab numbers.

## 0.5.4 – 2026-11-30

### Added

- **Dim the iPad between two hours.** The "…" menu on the iPad has "Always dim from"
  with an hour and "… until" with another, for example 22:00 until 7:00. In that time
  the screen stays dimmed every day, whatever the spaces do; a touch wakes it, and it
  dims again a minute after the last touch. This works next to "Dim when nothing
  happens" of 0.4.10, which a change of state still wakes outside these hours.

Only the iPad app changed. The Mac app of 0.5.3 is the same apart from its version.

## 0.5.3 – 2026-11-30

### Added

- **A shortcut per space.** In the Mac's settings under "Spaces" a space can get a
  shortcut of its own ("Toggle with"). Pressed in any app, it does what a click on the
  space in the menu does: a space that is off starts, a ready one stops, and before
  stopping a space that works or waits for you Kelpie asks first. Like the shortcut
  that opens the menu it needs ⌃, ⌥ or ⌘ and no Accessibility permission. The settings
  do not take a shortcut that another space or the menu already has. In `spaces.json`
  it is the key `shortcut` of the space's entry.

Only the Mac app changed. The iPad app of 0.5.1 or 0.5.2 works with it unchanged.

## 0.5.2 – 2026-11-29

### Added

- **Pin a space to the front, and an order of your own.** In the Mac's settings under
  "Spaces" a space can be pinned: it then always comes first in the menu and on the
  iPad and no longer moves when its state changes. A space can also get a place, a
  number: lower ones first, spaces without a number follow by name. With "Show active
  spaces first" the place counts within a state. In `spaces.json` these are
  `"pinned": true` and `"order": 1`.

Only the Mac app changed; the iPad shows the list as the Mac sends it. The iPad app of
0.5.1 works with it unchanged.

## 0.5.1 – 2026-11-29

### Added

- **Actions that run in a shell tab.** An action can be typed into a free shell tab of
  its space instead of being run out of sight, so you see it run and can stop it there:
  tick "in a tab" next to the action in the Mac's settings, or set `"tab": true` in
  `spaces.json`. That suits commands that keep running, such as a dev server or a log.
  Kelpie picks the free shell with the highest tab number that sits at its prompt (the
  agent starts in the lowest) and types nothing if there is none. It reports that the
  command was typed, not how it ends: the iPad's note reads "runs in a tab".

Both apps changed, and the protocol version is still 2. With an iPad app of 0.5.0 such
an action works too, but its note says "done".

## 0.5.0 – 2026-11-29

### Added

- **Actions: your own commands per space.** Besides starting and stopping its agent, a
  space can now have named commands such as "Tests" or "Restart containers". They are
  set in the Mac's settings under "Spaces" or in `spaces.json`:
  `"actions": [ { "name": "Tests", "run": "composer test" } ]`. Actions in `defaults`
  are offered for every space.
- On the iPad a long press on a space's button lists its actions. While one runs the
  button shows "▶ Tests …"; when it has ended, a short note says so, and a failure shows
  the last line of the error output. On the Mac the actions are in the menu under
  "Actions", and a failed action's output is kept in the menu like a failed hook's.
- An action runs like a hook, through `/bin/zsh -lc` in the space's folder, for up to 15
  minutes. It does not touch the agent: it runs in any state of the space and types
  nothing into a terminal. One action runs per space at a time.

The iPad sends only the name of an action; the Mac looks the command up in its own
configuration, so text from the iPad still never reaches a shell.

Both apps changed, and the protocol version is still 2. Actions need both apps of
0.5.0; an older app on either side simply offers none.

## 0.4.14 – 2026-11-29

### Added

- **A note when a newer Kelpie is released.** With "Check for new versions" switched on
  in the settings, the Mac app asks GitHub at most once a day for the latest release and
  shows "Kelpie x is available" in the menu, with a link to the release page. The note
  can be hidden per version, and the settings have a "Check now" button. Nothing is
  downloaded or installed. Off by default: without the switch Kelpie still sends no
  request to the network, and with it the request contains nothing about you or your Mac.

Only the Mac app changed. The iPad app of 0.4.12 works with it unchanged.

## 0.4.13 – 2026-11-29

### Added

- **Quiet hours for the Mac's notifications.** In the settings under "Notifications" you
  can set two times of the day, 22:00 to 7:00 unless changed. Between them the Mac posts
  no notification when a space needs you or an agent finishes, every day, and does not
  post them afterwards either. The menu bar icon, the menu and the iPad with its tone
  keep showing how things stand. Off by default.

Only the Mac app changed. The iPad app of 0.4.12 works with it unchanged.

## 0.4.12 – 2026-11-29

### Added

- **A warning before the iPad app expires.** An iPad app that is built and installed
  from Xcode carries a development profile with an end date; after it the app no longer
  starts. The app now reads that date and shows a notice two weeks ahead (two days ahead
  for the week-long profile of a free developer account), with the date and the hint to
  install it again from the Mac. Closing the notice hides it until the next day.
- The iPad's "…" menu shows until when the installed app is valid.

Only the iPad app changed. The Mac app of 0.4.11 works with it unchanged.

## 0.4.11 – 2026-11-29

### Added

- **A symbol per space.** A space can have a symbol of its own, drawn in the corner of
  its button on the iPad, so you find it by its shape and not only by its name. It is
  set in the Mac's settings under "Spaces" (the field "Symbol", with a preview), or with
  `"icon": "shippingbox"` in `spaces.json`. The value is the name of an SF Symbol, such
  as `globe`, `book` or `shippingbox`.

The color of a button still means its state and nothing else, which is why a space gets
a symbol and not a color of its own. The Mac menu does not show the symbol.

Both apps changed, and the protocol version is still 2. The symbol needs both apps of
0.4.11; an older app on either side simply shows none.

## 0.4.10 – 2026-11-29

### Added

- **The iPad dims when nothing happens.** For a board that stays on in a room at night.
  In the iPad's "…" menu, "Dim when nothing happens" can be set to 5 minutes, 15 minutes
  or 1 hour; it is off by default. When no space has changed its state and nobody has
  touched the screen for that long, the screen goes dark. It comes back when a space
  changes its state, for instance when an agent finishes or starts to wait for you, and
  when you touch it.
  - The first touch on the dimmed screen only wakes it. It cannot hit a button and stop
    a space by accident.
  - An agent that keeps working with new texts does not keep the screen bright; only a
    change of state does.
  - The app turns the iPad's own brightness down and gives it back afterwards, also
    when the connection is lost or the app leaves the foreground.

Only the iPad app changed. The Mac app of 0.4.9 works with it unchanged.

## 0.4.9 – 2026-11-29

### Added

- **A global keyboard shortcut for the Mac menu.** In the settings, "Open the menu
  with" records a shortcut of your choice. Pressed in any app, it opens Kelpie's menu,
  and closes it again; the spaces are then chosen with the arrow keys and return. There
  is no shortcut until you record one, and it needs ⌃, ⌥ or ⌘. Kelpie asks for no
  Accessibility permission for it. If macOS refuses the shortcut, usually because
  another app uses it, the settings say so.

The shortcut only opens the menu; it toggles no space by itself.

Only the Mac app changed. The iPad app of 0.4.8 works with it unchanged.

## 0.4.8 – 2026-11-29

### Added

- **Restart a space.** One action instead of a tap, a wait and another tap. On the iPad
  a long press on the button of a running space offers "Restart"; in the Mac menu there
  is a submenu "Restart" below the spaces. Kelpie stops the space as usual (`/exit`,
  then the `down` hook), waits until a shell of the space is back at its prompt, and
  starts it again (the `up` hook, then the agent command).
  - A space that works or waits for you asks first, as before a stop.
  - If the stop fails, nothing is started. If no shell comes back to its prompt within
    30 s, nothing is typed anywhere, and the message says that the space was stopped
    but not started again.
  - On the iPad the button shows "…" for the whole restart, not only until the agent
    is gone.

Both apps changed, and the protocol version is still 2. On the iPad the restart needs
both apps of 0.4.8: the iPad offers it only when the Mac says it can. In the Mac menu it
needs only the Mac app of 0.4.8.

## 0.4.7 – 2026-11-29

### Added

- **A note when `hc` is a version Kelpie was not checked with.** Kelpie is built and
  checked against a certain `hc` (0.1.22 so far). The Mac app now reads `hc --version`
  at its start, when the path changes and every half hour. For any other version the
  menu shows "⚠️ hc <version> was not checked with Kelpie", so that an `hc` update is
  the first suspect when something misbehaves. Kelpie keeps working as usual; the note
  can be hidden for that version, and a later version brings it back.
- The settings show the `hc` version found at the path.

Only the Mac app changed. The iPad app of 0.4.6 works with it unchanged.

## 0.4.6 – 2026-11-29

### Added

- **Stop all ready spaces.** One item for the end of the day, below the spaces in the
  Mac menu and in the iPad's "…" menu. It asks first and names the spaces it means, then
  stops each of them like a tap would: `/exit` to its agents, then its `down` hook.
  - Only spaces whose agents are all idle are stopped. A space that works or waits for
    you is left alone, also when one of its agents is idle, and so are hidden spaces.
  - Nothing is interrupted and nothing is started. A space that got new work between
    the question and its turn is left alone as well.
  - If one space cannot be stopped, the others are stopped all the same, and one
    message says which failed and why.

Both apps changed, and the protocol version is still 2. On the iPad the item needs both
apps of 0.4.6: the iPad shows it only when the Mac says it can. In the Mac menu it needs
only the Mac app of 0.4.6.

## 0.4.5 – 2026-11-29

### Added

- **Interrupt without stopping.** The question that comes before a working space is
  stopped has a second choice, "Interrupt only", on the iPad and in the Mac menu. It
  halts what the agent is doing and leaves the agent running, waiting for your next
  input: no `/exit`, and the `down` hook does not run. With several agents in a space,
  every one that works is interrupted; one that is idle or waits for you is not
  touched. The choice is not offered for a space that waits for you, because an
  interrupt would cancel the open question.

Both apps changed, and the protocol version is still 2. On the iPad the choice needs
both apps of 0.4.5: the iPad offers it only when the Mac says it can. In the Mac menu
it needs only the Mac app of 0.4.5.

## 0.4.4 – 2026-11-29

### Added

- **What a failed hook printed, in the Mac menu.** When an `up` or `down` hook fails,
  the menu gets a note above the spaces: "⚠️ <space>: hook failed (<time>)". Its submenu
  shows the hook's command and the last ten lines it printed, so you see why without
  running the hook by hand. "Copy output" puts the lines on the clipboard, "Remove this
  note" clears it; it also goes when the space is toggled with success. The note appears
  whoever asked for the toggle: the menu, the iPad or a notification.

The output stays on the Mac. The iPad shows the failure as before, with the last line
of the hook's error output.

Only the Mac app changed. The iPad app of 0.4.2 works with it unchanged.

## 0.4.3 – 2026-11-29

### Added

- **A stop button on the Mac's notifications.** The notification that a space needs you
  has a button "Stop agent", the one that an agent finished a button "Stop". macOS shows
  the button when the pointer is over the notification, or under "Options".
  - The button only ever stops. If the agent is gone by the time you press it, nothing
    happens; it does not start a new one.
  - Under "needs you" it stops the waiting agent without asking again. If you answered
    in the meantime and the agent works again, it is left alone.
  - Under "finished" it stops the idle agent. If the agent has new work or waits for
    you by then, it is left alone.
  - When the stop is refused or fails, a second notification says why.

Only the Mac app changed. The iPad app of 0.4.2 works with it unchanged.

## 0.4.2 – 2026-11-29

### Changed

- **Why a toggle failed, in your language.** When a space could not be started or
  stopped, the banner on the iPad and the alert on the Mac were always English. Kelpie
  now says the kinds of failure it knows in German or English: no free shell tab, an
  agent that kept working after the interrupt, a blocked agent that takes no input, a
  terminal that is gone, a failed or hanging hook, an invalid `spaces.json`, `hc` that
  cannot be started or does not answer. When stopping fails for some agents of a space,
  it names each terminal with its reason. What `hc` or a hook said itself is quoted
  unchanged.
- The line in the Mac menu for a failing `hc ls` follows the language too.

Both apps changed, and the protocol version is still 2. The Mac alert needs the Mac app
of 0.4.2, the iPad banner both apps of 0.4.2; an older app on either side shows the
English text as before.

## 0.4.1 – 2026-11-29

### Added

- **A tone when a space needs you.** The iPad can play a short tone of two notes when a
  button turns red, for the moments you are not looking at it. It is off by default and
  switched on in the iPad's "…" menu; switching it on plays it once. The tone follows the
  iPad's silent mode and leaves other audio playing. There is no tone when an agent
  finishes.

### Fixed

- **The time in a state was missing after the Mac app started.** 0.4.0 could only time
  the changes it saw itself, so every space began without a time. `hc` does know when an
  agent's status last changed (`status_ms` of `hc get`); the Mac app now takes the time
  from there. A space that has been blocked or ready for hours says so right away.

Both apps changed. The tone needs the iPad app of 0.4.1, the corrected times the Mac
app of 0.4.1; each works with the other side's 0.4.0.

## 0.4.0 – 2026-11-29

### Added

- **Progress on the button.** When an agent reports how far it is, the iPad draws it as
  a thin bar along the bottom edge of the space's button.
- **Time in the current state.** Next to the state the iPad says for how long the space
  has been in it: "blocked · 4 min", "working · 1 h 5 min". With several red buttons you
  see which has waited longest. `hc` does not know these times, so the Mac app notes
  each change itself: a space shows a time from its first change after the Mac app was
  started, not before, and never while it is off.
- **The menu bar icon shows the overall state.** It is red when a space needs you and
  orange while one works; otherwise it looks as before. Filled still means that an iPad
  is connected. Hidden spaces do not count.

Both apps changed, and they stay compatible: the protocol version is still 2. An iPad
app of 0.3.x works with the new Mac app and shows no times; the progress bar and the
times need the iPad app of 0.4.0, the times also the Mac app of 0.4.0.

## 0.3.2 – 2026-11-29

### Fixed

- **A space whose agent had finished was shown as working.** Claude Code reports the
  status `done` after a finished turn, while it waits at its prompt. Kelpie took every
  status other than `idle` for work in progress, so the space stayed orange. `done` now
  counts as idle: the space is green, the "finished" notification comes at that moment,
  and stopping the space sends `/exit` without interrupting first.

The state is worked out on the Mac, so the iPad app of 0.3.0 shows the right color as
soon as the Mac app is updated. Until the iPad app is updated too, it may still show a
finished agent's last text under the name.

## 0.3.1 – 2026-11-29

### Added

- **"Finished" notifications per space.** Whether the Mac notifies when an agent
  finishes can now be set for each space in the settings tab "Spaces" (yes, no, or as
  the default says), or with `"notifyFinished": true` in `spaces.json`. The switch in
  the general settings is what applies to every space that does not say itself. So the
  long run in one project can report back without every short answer elsewhere doing so.

Only the Mac app changed. The iPad app of 0.3.0 works with it unchanged; its buttons
pulse for every space as before.

## 0.3.0 – 2026-11-29

### Added

- **English.** Both apps are now in German and English. The language is chosen in the
  Mac app's settings (German, English, or the same as the system); the iPad follows the
  Mac as soon as it is connected and remembers the language. Until its first connection
  the iPad uses its own system language.

### Changed

- Without a choice, Kelpie follows the system: German on a German system, English on
  any other. On a German system nothing changes.
- The Mac tells the iPad the language in `hello`. The protocol stays at version 2; a
  0.2.0 app on the other side ignores the new field and stays German.

## 0.2.0 – 2026-11-29

The first published release.

### Added

- **A fourth state, red:** a space whose agent waits for a permission or an answer, or
  reports an error, is shown as „blockiert“ or „Fehler“ instead of „arbeitet“.
- **What the agent is doing:** its own short text under the space's name on the iPad
  and behind the state in the Mac menu.
- **Notifications on the Mac** when a space starts to need you and, if switched on,
  when an agent finishes. On the iPad the button pulses for a few seconds.
- **Colored markers in the Mac menu** in front of every space.
- **Hiding spaces** that should not appear in Kelpie, and **active spaces first**:
  needs you, working, ready, then off.
- **A settings tab for `spaces.json`:** agent command, hooks and hiding per space,
  without editing the file by hand.
- **Version and git commit** at the bottom of the Mac settings and in the iPad's menu,
  with a copyright notice.
- A release script for the Mac app (Developer ID, notarization) and a GitHub Actions
  workflow that builds and tests.

### Changed

- The protocol between the two apps is version 2. A Mac app and an iPad app of
  different protocol versions show a notice and toggle nothing; update both together.
- Stopping a waiting space asks for confirmation, like stopping a working one.

## 0.1.0 – 2026-11-29

The first working version. Not published.

- **iPad:** a grid with one button per Herdr space. Gray is off, green ready, orange
  working. A tap starts the agent in the space's first free shell tab or shuts it down
  with `/exit`; a working agent asks for confirmation first and is interrupted before
  it is stopped. Grayed out with the last known state while the Mac is not connected.
- **Mac:** a menu bar app with the same list and the same toggles, usable without an
  iPad. Settings for the path to `hc` and the agent command. Launch at login.
- **Connection:** over the USB cable only. The Mac app talks to the usbmuxd service of
  macOS directly, without `iproxy`; nothing listens on the network. Both sides
  reconnect by themselves after the cable was pulled or an app was restarted.
- **Configuration:** `~/.config/kelpie/spaces.json` with an agent command per space,
  `up` and `down` hooks, and `agent: none` for spaces without an agent.
- **Safety:** only the configured agent command or `/exit` is ever typed into a
  terminal; `hc kill` and `hc rm` are never used; an agent is started only in a shell
  that sits at its prompt.

## Requirements and limits

- macOS 14 or later with the Herdr app and `hc` (built and checked against `hc` 0.1.22;
  a later `hc` may need a later Kelpie)
- iPadOS 17 or later. The iPad app is not in the App Store and there is no binary of
  it; it has to be built from source.
- The user interface is in German and English. What an agent says about itself, and
  the error texts of `hc`, are shown as they come.
