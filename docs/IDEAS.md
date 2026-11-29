# Kelpie – Ideas for later

A collection of things Kelpie could grow into. Nothing here is decided or scheduled;
`docs/SPEC.md` stays the description of what Kelpie does today.

Every idea is measured against the lines Kelpie draws on purpose:

- The iPad stands next to the Mac, on the cable. No Wi-Fi, no remote access.
- Text from the iPad never reaches a shell. Only commands configured on the Mac run.
- No `hc kill`, no `hc rm`, no forced send into a blocked program.
- No third-party runtime dependencies.

Ideas that would move one of these lines are collected in their own section at the end.

Effort: **S** up to a day, **M** a few days, **L** more than that or with open questions.

## 1. Show more of what is already known

These need no new data source; the Mac already has the information.

| Idea | What it gives you | Effort |
|---|---|---|
| Progress on the button | `progress` (0 to 100) already crosses the cable but the iPad does not draw it. A thin bar at the bottom of the button. | S |
| Time in the current state | "blocked for 4 min", "working for 12 min". Shows at a glance which red button has waited longest. The Mac stamps the time of each change and sends it along. | S |
| Menu bar icon shows the overall state | Today the icon only tells whether an iPad is connected. It could turn red when a space needs you and orange while something works, so the Mac is useful without the iPad in view. | S |
| Several agents per space | A space with two agents shows only its leading one. A long press could open a sheet listing every agent with its status and text. | M |
| Why a toggle failed, in the user's language | A `result` message is always English and comes straight from `hc`. Map the known error kinds (`blocked`, `not_found`, no free shell tab, failed hook) to texts in both languages. | S |
| Hook output | When an `up` or `down` hook fails, only the failure is reported. Keep the last lines of its output and show them in the Mac menu. | S |

## 2. The iPad as a better status board

| Idea | What it gives you | Effort |
|---|---|---|
| Sound or haptic when a space needs you | The specification says "there is no sound". An optional short tone when a button turns red, with its own switch, for the moments you are not looking at the iPad. | S |
| Blocked spaces first and larger | When one space is red and nine are gray, the red one could take a double-width tile. | M |
| Own order and pinning | Sorting is alphabetical within a state. Let a space be pinned to the front, or let the order be set by hand in the Mac's settings (`order` in `spaces.json`). | M |
| Color or symbol per space | An optional `icon` (SF Symbol name) or accent color per space in `spaces.json`, to find a space by shape and not only by name. | S |
| Night dimming | The screen stays awake while connected. Dim it after a time without changes, or between two set hours, and wake it on a change. | S |
| iPhone layout | The same app on an iPhone on the cable: a single column instead of a grid. The core does not care about the device. | M |
| Live Activity or lock screen widget | The count of spaces that need you and that work, visible with the iPad locked. Needs the app to keep its listener alive in the background, which iPadOS limits; to be checked before anything is built. | L |

## 3. More than one switch per space

Still only commands that are configured on the Mac; the iPad picks, it does not type.

| Idea | What it gives you | Effort |
|---|---|---|
| Several agent commands per space | `"agents": {"Claude": "sandbox run claude", "Codex": "sandbox run codex"}`. A tap starts the first, a long press offers the others by name. | M |
| Extra buttons for configured commands | Named actions per space in `spaces.json` ("Run tests", "Restart containers"), run like hooks through `/bin/zsh -lc` on the Mac. The iPad sends the action's name, never a command. Turns the iPad into a small switch panel for the project. | M |
| Groups | "Start everything for phpMyFAQ", "Shut everything down for the day". A group is a named list of spaces in the configuration; its button toggles them one after another and reports what did not stop. | M |
| Stop all | One button with confirmation that sends `/exit` to every idle agent and leaves working ones alone, for the end of the day. | S |
| Interrupt without stopping | Today a tap on an orange button interrupts and then exits. A second choice in the confirmation: interrupt only (`hc interrupt`), agent stays. | S |

## 4. The Mac app on its own

| Idea | What it gives you | Effort |
|---|---|---|
| Global keyboard shortcut | Open the menu, or toggle a chosen space, from anywhere. | S |
| Shortcuts and App Intents | "Start space", "Stop space", "Spaces that need me" as actions for the Shortcuts app, and with that for Focus modes, automations and Spotlight. | M |
| Notification with an action | The "needs you" notification gets a button "Stop agent", and the "finished" one a button "Stop" as well. | S |
| Quiet hours | No notifications during a Focus mode of your choice, or between two set hours. | S |
| Desktop widget | A WidgetKit widget with the same list as the menu. Needs an app group and a shared snapshot file; the app has no sandbox today, so the widget extension would be the first sandboxed part. | M |
| Update notice | A check against the GitHub releases page, at most once a day and only if switched on, that says a newer version exists. An outgoing request only; still nothing listens. | S |
| Warning before the iPad profile expires | The iPad app carries a development profile that runs out. The iPad can read its own expiry date and show a notice a few days ahead. | S |

## 5. Automation

| Idea | What it gives you | Effort |
|---|---|---|
| Stop agents that have been idle for long | "Shut down an agent that has been ready for more than n hours", per space or as a default. Frees the Box. Off by default, and never applied to a working or blocked agent. | M |
| Start at a time | "Start these spaces on weekdays at 8:00." A small schedule in `spaces.json`. | M |
| Restart a space | Stop, wait for the shell prompt, start again. One action instead of two taps with a wait in between. | S |
| Conditions for hooks | Run the `down` hook only when no other space of the same group still runs, for projects that share containers. | M |

## 6. History

| Idea | What it gives you | Effort |
|---|---|---|
| Today's log | A list of state changes with times: when a space started, when it needed you, how long you let it wait. Kept in memory or in a small file under `~/Library/Application Support`. | M |
| Numbers per day | Hours worked per space, number of interruptions, average wait while blocked. A chart in the Mac's settings. | M |
| Export | The log as CSV or JSON for your own evaluation. | S |

## 7. Under the hood

| Idea | What it gives you | Effort |
|---|---|---|
| `hc` version check | Kelpie was checked against `hc` 0.1.22. Read `hc --version` at start and show a notice for a version that was never tested. | S |
| Talk to herdr-core through `hc connect` | One long-lived process speaking the API instead of a new `hc` process per call. Fewer processes, and `msg` without the extra `hc get` per agent. The API shape differs from the command line's (see SPEC 2.2), so the parser would get a second input. | L |
| Compatibility across protocol versions | Today a version mismatch stops everything. The Mac could speak the older version to an iPad that was not updated yet, which matters because the iPad app has to be rebuilt and reinstalled by hand. | M |
| Several devices at once | The Mac already tries every attached USB device; make it official that an iPad and an iPhone show the same board together, and test it. | M |
| UI tests | The logic is covered, the two user interfaces are not. Snapshot tests of the button grid in all states and both languages, driven by the demo mode. | M |
| Release of the iPad app through TestFlight | No more expiring development profile and no build per device. Needs App Review for external testers, and an answer to what a reviewer sees without a Mac on the cable (the demo mode could serve). | L |

## 8. Ideas that would move a line

Listed so they are not forgotten, and so the reason they are not built stays written down.

| Idea | Which line it moves |
|---|---|
| Answer a permission from the iPad ("allow once") | SPEC section 1 puts answering an agent's questions out of scope, and Kelpie never sends into a blocked program. A fixed key press through `hc keys` would not be free text, but the iPad would approve something it cannot show in full. |
| Show the agent's screen on the iPad (`hc read`) | Out of scope, and terminal contents would cross the cable. Today only names, states and short texts do. |
| Bring the space to the front on the Mac with a tap | Harmless and useful next to the Mac, but `hc` has no command that focuses a space in the Herdr app. It would need a URL scheme or an API from Herdr. |
| Control over Wi-Fi or Tailscale | Out of scope by design: the iPad sits beside the Mac, and nothing listens on the network. |
| Several Macs on one iPad | Out of scope. The cable goes to one Mac; a hub with two Macs is not a setup usbmux offers from the iPad's side. |
| Spaces on other machines (`hc machine`) | `hc` can reach remote machines. Kelpie groups by `where` and assumes local shells; hooks would run on the wrong machine. |
| Create spaces or tabs from the iPad | Kelpie creates no terminals, because the Herdr app assigns them through internal labels (SPEC 2.3). |

## Where to start

Three small ones that pay off daily and touch no line:

1. Progress on the button and time in the current state (both are display only).
2. Menu bar icon that shows the overall state.
3. Optional sound on the iPad when a space needs you.

Of the larger ones, extra buttons for configured commands (section 3) changes most what
the iPad is good for, while keeping the rule that the iPad only ever picks from what the
Mac has configured.
