Spread Ring is a single addon with no dependencies. Install it like any
other addon, enable it, and the ring shows at the default 10 yards. There
are no permanent on-screen buttons; the ring takes no clicks.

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
- **Camera Calibration**: pitch, field-of-view scale, your character's
  standing/mount/shapeshift heights, the saved camera view slot with Save
  and Snap buttons, and a target-distance hint.
- **Appearance**: primary and buffer colours, stroke thickness, opacity,
  and Reset Defaults.

Everything you set is remembered. Only the three height numbers are kept
per character; everything else is shared.

## The ten-second calibration

The ring is drawn for the camera angle you tell it you are using, so match
the two once:

1. Raid at a steep, comfortable camera angle (roughly 65 to 80 degrees
   down). Near 70 degrees, being out by 10 degrees changes the ring by only
   about 5 to 7 percent.
2. Set **Pitch** to that angle.
3. Save the view with **Save Camera View**, then restore it any time with
   the Snap View button, `/sr snap`, or its keybind. The snap only ever
   happens when you ask for it.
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
in combat exactly as out of it; whether the saved-view snap lands on
exactly the saved angle in the live client is still on the in-game
check list.

Next: [Slash and Keybinds](Slash-and-Keybinds).
