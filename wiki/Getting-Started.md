---
okf_version: "0.2"
type: WikiPage
title: Getting Started
tier: beginner
status: stable
---

Spread Ring is for World of Warcraft: Forever and needs no other addons.

1. Download the install ZIP (`SpreadRing-<version>.zip`) from the [latest release](https://github.com/meyverick/SpreadRing/releases/latest). Do not use the automatically generated source archive.
2. Extract the `SpreadRing` folder into your game's `_forever_/Interface/AddOns` folder. `SpreadRing.toc` should be directly inside `SpreadRing`, not inside a second nested folder.
3. Start or restart WoW and enable Spread Ring in the AddOns list. The ring starts at 10 yards. It has no permanent on-screen buttons and takes no clicks.

## Your first ring

- `/sr <yards>` sets the radius (2 to 40 yards).
- `/sr toggle`, `/sr show` and `/sr hide` switch the ring itself.
- Bound keys cycle the radius presets (5 / 8 / 10 / 12 / 15 yards) and the
  pitch presets (50 / 70 / 88 degrees): see
  [Slash and Keybinds](Slash-and-Keybinds).

## The settings window

Open it out of combat by typing an empty `/sr`, or by clicking the Spread
Ring entry in the Addon Compartment. There is no dedicated settings
keybind. The window closes itself when combat starts, and it will not open
while you are fighting; the ring behind it is unaffected either way.

The window has three sections:

- **Ring & Visibility**: on/off, when the ring shows, radius, the optional
  dashed safety buffer ring and its width, and the cardinal ticks.
- **Camera Calibration**: pitch and field-of-view scale for the selected
  camera view, your character's standing/mount/shapeshift heights, the view
  selector with Save, Snap and Reset View buttons, and a target-distance hint.
- **Appearance**: primary and buffer colours, stroke thickness, opacity,
  and Reset Defaults.

Everything you set is remembered. Pitch and FOV scale are kept per camera
view, the three height numbers per character, and everything else is shared.

## The ten-second calibration

The ring is drawn for the camera angle you tell it you are using, so match
the two once:

1. Pick a camera view. Each starts with the pitch of the game's stock camera
   for that view. Changing views with the game's own view keys switches the
   ring to that view's settings too.
2. To use your own angle, move the camera where you want it (65 to 80 degrees
   down is most forgiving), then press **Save Camera View**.
3. Set **Pitch** to that angle. Restore the view any time with **Snap View**,
   `/sr snap`, or its keybind.
4. Out of combat, target another player. The hint in the window reads the
   distance bracket (inside 9.9 yards, 9.9 to 11.1 yards, or beyond). Stand
   at the bracket edge you care about and compare it with the ring; nudge
   **FOV scale** until they agree (raise it if the ring reads too big,
   lower it if too small).

> [!NOTE]
> The distance brackets have been verified headlessly, in tests against
> modelled distances — not yet against a real target in the game. The
> physical calibration is likewise unmeasured: whether the default FOV
> scale of 1.0 matches the live camera is still to be checked in game,
> so treat 1.0 as the documented-assumption value until then. See
> [Calibration and Limits](Calibration-and-Limits).

## With a controller

Once the settings window is open in the game's controller interface, the
D-pad moves through every control (the list scrolls with you), the confirm
button grabs a slider or dropdown to step it, and the back button closes
the window. Mouse and keyboard players see no focus ring or hints. In
simulation and headless tests, ring commands and keybinds keep working
in combat. That testing does not establish how precisely the live
client restores a saved camera view.

Next: [Slash and Keybinds](Slash-and-Keybinds).
