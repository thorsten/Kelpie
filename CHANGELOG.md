# Changelog

## 0.2.0 – 2026-11-29

The first release. Earlier builds were all called 0.1.0 and were never published.

### What Kelpie does

- **iPad:** a grid with one button per Herdr space. Gray is off, green ready, orange
  working, red needs you (the agent waits for a permission or an answer, or reports an
  error). Under the name the agent's own short text. A tap starts the agent in the
  space's first free shell tab or shuts it down with `/exit`; working and waiting agents
  ask for confirmation first. A button pulses when its space starts to need you or its
  agent finishes.
- **Mac:** a menu bar app with the same list and the same toggles, usable without an
  iPad. Notifications when a space needs you and, if switched on, when an agent
  finishes. Launch at login.
- **Connection:** over the USB cable only. The Mac app talks to the usbmuxd service of
  macOS directly; nothing listens on the network.
- **Configuration:** per space the agent command, an `up` and a `down` hook, and whether
  the space is hidden, in the settings window or in `~/.config/kelpie/spaces.json`.
  Active spaces are listed first.

### Requirements

- macOS 14 or later with the Herdr app and `hc` (built and checked against `hc` 0.1.22)
- iPadOS 17 or later; the iPad app has to be built from source
- Both apps speak protocol version 2 and have to be updated together when it changes

### Known limits

- The user interface is German only.
- The iPad app is not in the App Store and there is no binary of it.
- Kelpie follows what `hc` 0.1.22 prints; a later `hc` may need a later Kelpie.
