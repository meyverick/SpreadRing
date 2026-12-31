---
okf_version: "0.2"
type: WikiPage
title: Slash and Keybinds
tier: practitioner
status: stable
---

Every command works as `/sr` or `/spreadring`. Ring commands work during
raid combat; only opening the settings window and resetting refuse, with
one short chat line each.

## Slash commands

| Command | What it does |
| --- | --- |
| `/sr` (empty) | Open or close the settings window. Out of combat only. |
| `/sr toggle` | Show or hide the ring. |
| `/sr show` / `/sr hide` | Show or hide the ring. |
| `/sr <yards>` | Set the radius. Valid range is 2 to 40 yards; anything else is rejected with the bounds stated. |
| `/sr pitch <degrees>` | Set the selected view's camera pitch. Valid range is 10 to 89 degrees. |
| `/sr snap` | Snap the camera to the selected view. |
| `/sr reset` | Restore every setting to its default. Out of combat only. |

## Key bindings

In the game, go to **Keybindings → AddOns → Spread Ring**:

| Binding | What it does |
| --- | --- |
| Show or hide the spread ring | Toggles the ring. |
| Cycle spread radius preset | Next radius preset: 5, 8, 10, 12, 15 yards. |
| Cycle camera pitch preset | Next pitch preset for the selected view: 50, 70, 88 degrees. |
| Snap camera to saved view | Restores the selected camera view. |

There is no settings keybind: open the window with an empty `/sr` or the
Addon Compartment entry, as described in
[Getting Started](Getting-Started).

## Combat notes

- In simulation and headless tests the ring stays live and keeps
  following your camera zoom in combat, and every ring command and
  binding above keeps working there. Those tests do not establish how
  precisely the live client restores the saved camera angle mid-fight.
- Entering combat closes the settings window and clears its calibration
  hint. Asking to open it while fighting gets one chat line and nothing
  else changes.
- The snap command only ever fires when you press it; nothing moves your
  camera on its own, frame by frame or otherwise. Whether the restored
  angle in the live client is exactly the saved one has not been
  measured yet.

Next: [Calibration and Limits](Calibration-and-Limits).
