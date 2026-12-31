---
okf_version: "0.2"
type: WikiPage
title: Calibration and Limits
tier: advanced
generated: { by: "agent:wow-addon-engineer", at: 2026-12-31T00:00:00Z }
status: draft
sources:
  - { id: projector, resource: "projection.lua" }
  - { id: projection-tests, resource: "tests/test_projection.lua" }
---

# Calibration and Limits

Spread Ring has no separate picture of your character in the world. Instead it
rebuilds, point by point, where the edge of a ground circle at a chosen radius
would appear on your screen for the camera you are using right now. This page
explains that model, the two settings that tune it, and where it stops being
true. A fresh-start keybinding check does not measure projection accuracy.
Treat the default camera calibration as a starting point for your setup.

## The model in one paragraph

Imagine your feet at the centre of a flat floor, and your camera floating some
distance behind and above you, tilted down at a chosen angle. Every point on
the edge of your circle has a true position in that space: sideways, forwards
or backwards along the floor, and at floor height. The projector moves each
point into camera space, throws away anything closer than half a yard to the
camera, and then divides sideways and vertical offsets by depth, scaled by a
focal length. That division is ordinary pinhole perspective: points near you
spread apart on screen, points far from you bunch together, and the near edge
of the circle always occupies more of the screen than the far edge when the
camera is tilted. A flat picture of a circle, stretched to fit, cannot do
this — which is why the ring is computed in 3D instead.

The focal length is built from the configured camera field of view. In this
model that setting is read as the horizontal field of view at the 16:9
baseline: the projector converts it to the matching vertical angle for a
16:9 screen, then divides the resulting focal length by the fovScale
calibration factor described below (a larger fovScale gives a shorter focal
length, and therefore a smaller ring). Zoom,
field of view, screen size and your character's height are read fresh whenever
they change, so the ring grows as you zoom in and shrinks as you zoom out.

## Why a steep camera angle is your friend

You cannot read your true camera tilt from a normal addon, so Spread Ring
asks you to tell it the angle instead (calibrated pitch, kept separately for each camera view).
If your real camera is steeper or shallower than that setting, the ring is
wrong by an amount that depends on the angle. Near a steep raid angle the
error grows slowly: around 70 degrees, being out by 10 degrees changes the
ring's size by only about 5 to 7 percent. At shallow angles the same mistake
costs far more, and the near and far edges drift apart noticeably. The
optional outer safety ring exists for exactly this margin: set it a yard or
two beyond the distance you must keep, and tilt error eats the margin before
it eats your safety.

Practical habits that keep the model honest:

- Play at a steep, comfortable camera angle (roughly 65 to 80 degrees down).
- Calibrate the pitch once in a quiet place, then leave it alone in fights.
- If you move the camera in a fight, expect the ring to be approximate until
  you snap it back (see below).

## Anchoring the angle with a saved camera view

The game itself remembers camera positions: you can save the current camera
to a numbered view slot, and later snap back to it. Spread Ring uses
that as its anchor. While standing still out of combat, set the camera angle
you actually raid at, save it to the chosen slot, and from then on one
keybind (or the snap command) asks the game to restore that saved view
mid-fight. Whether the restoration lands exactly on the saved angle in the
live client is part of the human verification still pending — it is not
guaranteed here.
The snap is only ever sent when you ask for it — never automatically, frame
by frame — so there is no drift to accumulate and nothing fights your mouse.
Calibrated pitch and the saved view work as a pair: the saved view is the
intended real angle, the pitch setting tells the projector what that angle
is meant to be.

## The two calibration numbers

Each of the five camera views keeps its own pair. Editing either one, in the
window, with `/sr pitch` or with the pitch preset key, saves it to the
selected view only.

- **Calibrated pitch**: the camera tilt of that view, in degrees looking down.
- **FOV scale** (default 1.0): a correction that divides the focal length.
  Raising it shrinks the ring; lowering it grows the ring. If live rings
  consistently measure a touch large or small against a known distance,
  increase it when the ring reads too big, decrease it when too small.

Radius, safety buffer and appearance are shared by all views, so switching
views never changes your spread distance.

## Default values per view

| View | Default pitch | Stock camera |
| --- | --- | --- |
| 1 | 10 (lowest setting) | First person; the ring is hidden |
| 2 | 10 | Close, nearly level |
| 3 | 20 | Close, slightly raised |
| 4 | 30 | Far, raised |
| 5 | 10 | Far, nearly level |

These match the game's stock camera positions as recorded for older clients.
**They have not been measured on Forever.** These angles are shallow, where
small errors matter most. For a steeper raid camera, move the camera where
you want it, press **Save Camera View**, and set that view's pitch to match.

**Reset View** restores the selected view's stock camera and default pitch and
FOV scale. It replaces a camera you saved in that slot. **Reset Defaults**, at
the bottom of the window, resets every addon setting but leaves your saved
camera positions alone.

A quick out-of-combat check once the settings window exists: target another
player and use the distance hints there (inside 9.9 yards, 9.9 to 11.1 yards,
or beyond) to place a known yardstick at your feet, then compare it with the
ring. **This check has not been run in the live client yet.** The default FOV
scale of 1.0 is the documented-assumption value, not a measured one, and the
exact figure observed in game should replace it when a human runs the check.

## Height above the floor

The camera does not sit at your feet; it pivots at a height that depends on
your character. Standing, that height is seeded from your race (shorter races
sit lower) and can be fine-tuned. Mounting raises the pivot, and shapeshift
forms adjust it down a little; both offsets are settings. Because the pivot
height moves every projected point, mounting visibly shifts the ring — that
is the model working, not a bug. If the ring seems to float or sink after
mounting, the mount offset wants a small adjustment.

## Limits of the model

- **Flat ground only.** The ring is drawn on the mathematical floor plane
  through your feet. Slopes, stairs, ledges and bridges bend the real floor
  away from that plane, and the ring will not follow them. On flat raid
  floors this is invisible; on uneven terrain treat the ring as approximate.
- **Your pitch is assumed, not measured.** Tilting the camera mid-fight
  without snapping back to the saved view makes the ring approximate, worst
  at shallow angles (see above).
- **Very close camera.** Below about 2 yards of zoom the camera is inside
  the ring's own territory, so the ring hides itself in first person. When
  the chosen radius reaches past the camera, the part behind the camera is
  clipped cleanly at the near plane instead of wrapping around the screen.
- **Airborne.** While falling, the ring fades to a fraction of its brightness
  rather than pretending the floor is still right under you.
- **Walls and zoom.** If the game shortens your camera distance when your
  back is to a wall, the ring follows whatever distance the game reports.
  Whether that reported distance is the collided distance or the requested
  one on this client is **not yet verified in game** and is on the list for
  the human test; interiors with tight corners are where you would notice.
- **No secret or restricted data.** The ring uses only camera zoom, field of
  view, screen size, stance and your own settings — all readable in raid
  combat. It never reads ally positions, ranges or combat statistics, so it
  keeps working exactly when those are locked away.

## Verification limits

Headless tests cover the projection math, including tilted perspectives.
They do not measure the matching live FOV scale, camera wall collision, or
how precisely the real camera returns to its saved angle. Following the game's
view keys and **Reset View** have also been tested only outside the live game.
