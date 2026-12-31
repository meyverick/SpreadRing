---
okf_version: "0.2"
type: WikiPage
title: Spread Ring UI Brief
tier: practitioner
generated: { by: "agent:wow-ui-engineer", at: 2026-12-31T00:00:00Z }
status: draft
sources:
  - { id: design-d3, resource: "openspec/changes/add-spread-ring/design.md (D3)" }
  - { id: design-d5, resource: "openspec/changes/add-spread-ring/design.md (D5)" }
  - { id: design-d7, resource: "openspec/changes/add-spread-ring/design.md (D7)" }
  - { id: interface-spec, resource: "openspec/changes/add-spread-ring/specs/spread-ring-interface/spec.md" }
---

# Spread Ring UI Brief

What the ground ring is for, what the settings window must hold, and the
boundaries both surfaces obey. This brief describes the intended surfaces
only; the ring overlay and the window themselves are built in later tasks.

## Job and moment

Two surfaces, two different moments.

- **The ground ring (the HUD)** is for the middle of a fight. A raider who
  must stand a set distance from the group needs to see that distance at
  their feet, at a glance, without looking away from the floor. The ring
  answers one question — "am I inside or outside my yard line?" — and it
  must keep answering it during raid combat, when the usual range and
  position readings are locked away. It is never a button, never a panel,
  and never something the player has to open.
- **The settings and calibration window** is for the quiet moments: out of
  combat, standing still, matching the ring to the camera the player
  actually raids with. It is opened on purpose (empty `/sr` command or
  the Addon Compartment entry — there is no dedicated settings keybind)
  and closed again on purpose. It never opens by itself and never needs
  to be open while fighting.

The priority order behind every choice below is the workspace one:
combat safety first, then keeping the world readable, then complete
controller access, then clarity, then style.

## The ground ring

### What it looks like in play

- One crisp stroked circle centred on the player's feet, drawn in screen
  space from the live camera, so it grows as the player zooms in and
  shrinks as they zoom out. The near edge of the circle is farther from
  the feet on screen than the far edge whenever the camera is tilted —
  that asymmetry is the truthful perspective shape, not a defect.
- An optional fainter outer ring a small, chosen distance beyond the
  first (the safety margin), drawn dashed so the two rings can never be
  confused at a glance.
- Optional short radial ticks at the four cardinal sides (front, back,
  left, right), for finding the edge in the rush of a fight.
- Zero filled interior. The floor under the ring — ground effects,
  telegraphs, other players' feet — stays fully readable. Nothing about
  the ring may obscure a mechanic it exists to help the player survive.

### Fit and visibility

- The ring lives on a non-interactive layer behind the normal interface:
  it takes no clicks, captures no pointer, and shows no buttons. There
  are zero permanent on-screen controls for the ring.
- Its size follows the camera continuously: zoom, field of view, screen
  size, interface scale, and the player's stance (standing, mounted,
  shapeshifted, falling) all feed it. When nothing has changed, nothing
  is recomputed — the display is still, not busy.
- At very close zoom (first person) the ring hides itself rather than
  drawing nonsense. While airborne it fades to a fraction of its normal
  brightness instead of pretending the floor is underfoot.
- When the chosen radius reaches past the camera, the part behind the
  camera is clipped cleanly; the ring never wraps or inverts across the
  screen.
- Colours come only from the shared FlareUI palette (readable over any
  world backdrop), and the primary and buffer colours are chosen
  separately so the dashed margin ring always reads as secondary.
- Visibility is governed by a mode (always, in combat, in raid, or
  manual) on top of the plain on/off choice. There are no encounter
  tables and no boss-specific automatic sizes: in a fight the player
  chooses, or the mode they set beforehand chooses.

### Combat boundary

The ring is the combat-safe surface. It stays live, keeps following the
camera, and remains controllable in raid combat through the slash
commands and the bound keys (show/hide, set the radius in yards, cycle
the radius and pitch presets, snap the camera to the saved view). None
of that reads ally positions, ranges, auras, or any secret combat
value. Entering combat never hides the ring on its own; only the
player's visibility mode and toggle do.

## The settings and calibration window

### Job and shape

One Heavy Bronze window (tiled stone behind a bronze frame, the shared
FlareUI shell) with a single scrolling column of collapsible sections,
on the shared 8-unit rhythm with compact controls of at least 20 units.
It opens at a comfortable size, can be resized down to a derived minimum
that always keeps every control reachable, remembers where it was put,
and refuses to be dragged or resized during combat. The ground ring
stays visible behind it, updating live as settings change, so the
player calibrates against the real thing.

The three sections, top to bottom:

1. **Ring & Visibility** — turn the ring on or off; when it shows
   (always, in combat, in raid, manual); the radius in yards; the
   safety-buffer switch and its width; the cardinal-ticks switch.
2. **Camera Calibration** — the calibrated camera pitch; the field-of-view
   scale correction; standing height, mount offset, and shapeshift
   offset fine-tuning; the saved camera view slot (1–5) with Save and
   Snap buttons; and a read-only hint cell showing the out-of-combat
   target-distance bracket (inside 9.9 yards, 9.9–11.1 yards, beyond,
   or no target) as a yardstick for the ten-second calibration check.
   The hint is a flat label, not a button — it takes no input.
3. **Appearance** — primary colour and buffer colour choices from the
   shared palette, stroke thickness, opacity, and a Reset Defaults
   action with the usual confirmation care.

Every control is reachable by mouse, keyboard, and controller, carries
its value in a readable readout, and persists across sessions. Almost
everything is shared between the player's characters; only the three
height numbers (standing height, mount offset, shapeshift offset)
persist per character, since they describe one character's body.

### States

- **Normal:** the window is open out of combat; every control is live
  and the ring behind it reacts on the same frame the control changes.
- **Combat-locked:** starting combat closes the window at once — it
  never stays open over a fight — and asking to open it in combat is
  refused with one short chat line. The ground ring is unaffected.
- **No target (calibration hint):** the hint reads as guidance to target
  a player out of combat, in the dim note style, never as an error and
  never as a blank gap.
- **In-range brackets:** the hint shows the matching yard bracket in
  plain words. A zero or missing distance is information ("no target"),
  not an empty state to hide.
- **Disabled:** controls that cannot act during combat (Save View, Snap
  View buttons, Reset) read disabled rather than silently doing nothing
  if reached; the read-only hint simply clears when combat begins.

### Gamepad boundary

The window is gamepad-first but mouse-and-keyboard friendly:

- In controller mode, spatial D-pad focus moves through every control,
  sliders and dropdowns are grabbed and stepped, the back button closes
  the window, and a glyph hint bar names the actions. Focus is a crisp
  gold ring; a grabbed control shows the stronger grab colour.
- In mouse-and-keyboard mode there are no focus rings and no glyph
  hints at all — the window looks like a plain settings window.
- Controller capture pauses during combat, while a modal is open, and
  while typing in a text field, exactly like every other FlareUI
  surface. The ground ring itself needs no controller handling: it is
  not interactive.

## What "good" looks like (verification shape)

Both surfaces are proven in the headless simulator with real client art
and zero unresolved references, across the small, standard, and large
viewports (1280×720, 1920×1080, 2560×1440), over black, grey, and white
backdrops, and at the window's minimum size — then read back in words
from unannotated captures: clean ring interior with the floor readable,
no clipped or overlapping controls, and selected versus unselected
states clearly distinct. The controller scenario additionally walks
every control with the D-pad, steps a slider, and closes with the back
button; the combat scenario proves the window closes while the ring
stays live. Anything the simulator cannot show stays listed as a
human in-game check, never as a pass.

## Art

The window uses the adopted FlareUI engine (Heavy Bronze chrome, dark
chamfered section boxes, shipped font objects, palette colours) and
clean-room generated media. The ring's line segments are painted with
the engine's flat texture and palette colours only — no flat-colour
painting outside the style module, no literal font paths, no colour
escape codes anywhere in the addon.
