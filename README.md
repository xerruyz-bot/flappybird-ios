# flappybird-ios

A Theos tweak for Flappy Bird with a floating “XERX” panel. Each toggle
captures the value it changes and restores it when switched off; **Reset all**
returns every captured value to the default. The panel is a bottom sheet with
Flaticon icons, one-line explanations, an active-count pill, per-cheat progress
bars, and an honest status line.

> The current build is arm64 and uses the SpriteKit scene/score-label path. The
> 32-bit ARMv7 cheat core (`Cheats.c`) is separate and is covered by host tests;
> see “Two targets” below.

## GUI behaviour

* Floating 56 pt circular bird button in the bottom-right, above the home
  indicator, with an active-count badge and a dark 44 pt inner disc. It hides
  while the panel is open and is the only way back in when minimized.
* Bottom sheet: 12 pt side margins, 22 pt corners, dark material (solid under
  Reduce Transparency), animated 2 pt green-free rainbow border, 1 pt rainbow
  divider, hairline border, soft shadow. There is no top accent bar. Width is
  screen-aware (max 420 pt, 280 pt floor); height is 382 pt by default and
  resizes to a 620 pt maximum, clamped to the available screen.
* Header: 36 pt bird mark, 20 pt animated glitch “XERX” title, subtitle,
  status pill (“N active”/“idle”), and a minimize button. The title has a
  red/cyan glitch slice plus a slow hue/pulse; motion is instant under Reduce
  Motion.
* Four 58 pt rows: 34 pt icon tile with a 22 pt Flaticon glyph, 14 pt name,
  10.5 pt explanation, 8 pt state dot, 60 pt switch, and a 4 pt rainbow
  progress track at the bottom that sweeps left-to-right while the cheat is on.
  Active rows get a teal tint and a light icon; off rows hide the progress bar.
* Footer: “Reset all” and a two-line status line (green = restored, cyan = on,
  amber = hook required, red = write failure).
* Resize handle: a 30 pt round lower-right grip with a yellow triangle. Hold and
  drag to resize the panel; the handle stays pinned to the bottom-right corner
  and the panel clamps to 280–420 x 382–620 pt (or the smaller screen limit).
* Open/close use a damped spring (instant under Reduce Motion) and a light
  haptic. Toggles persist under the `fbios.*` keys.
* A 0.5 s sync timer only discovers new pipe nodes (new rounds) and refreshes
  the score label. It does **not** rewrite existing physics bodies or assets.

## Cheats and restore behaviour

| Toggle | Active behaviour | Off / reset behaviour |
| --- | --- | --- |
| No Pipes | Hides detected pipe nodes and clears their collision masks | Restores each node’s original `hidden` and collision mask; new nodes continue to be tracked |
| God Mode | Clears collision masks on detected pipes; repairs game-over state for the frame | Restores masks; if the bird is inside a pipe body, reseeds a valid formation ahead of the bird |
| Infinite Score | Pins the score label to `INF` in the arm64 SpriteKit path (display only) | Restores the captured label text. The legacy 32-bit core increments the engine score instead |
| High Score | Writes `score.dat` (int32 best, plays) and `NSUserDefaults` `bestScore`, stores originals | Restores both the file and defaults to the captured originals |

**What is real vs display-only:** the arm64 build can really hide/clear pipes
and pin a visible score label, but it does not rewrite the game’s internal
score, physics, or fly/speed/gap logic. God Mode covers pipe collisions, not
the ground or every other body. High Score only works if the target app reads
the same `score.dat`/defaults keys. If no pipe nodes or score label are found,
the status line says “hook required” instead of pretending the toggle worked.
The legacy `Cheats.c` core has real 1.2 engine cheats (including per-frame
infinite score and collision repair) but is not wired into the arm64 build; it
needs a verified `game_frame` hook for a specific IPA. See
[CHEATS_RESEARCH.md](CHEATS_RESEARCH.md) for the current research, source
links, and the 1.2 file/edit methods.

No cheat rewrites `atlas.txt` at runtime. The old patcher only matched
three-field lines while the real file has seven fields, so it was a no-op that
rewrote the bundle; the scene path replaces it.

## Two targets

* **SpriteKit mod (current arm64 build):** the panel manages `SKSpriteNode`
  pipes and the numeric score label. This is the path that loads in the current
  build and the one the UI toggles drive.
* **Legacy 1.2 ARMv7/ARMv7s (OpenGL ES 2):** `Cheats.c` implements the same
  four cheats against the reconstructed `Game`/atlas structs (`game_frame` at
  0x10b18 ARMv7 / 0x10ba0 ARMv7s, `engine_schedule` at 0xe754). It is a pure
  C core with pre/post frame hooks and `score.dat` persistence. A device build
  must install the `game_frame` hook after verifying the instruction signature
  for the exact IPA; do not hook an unverified address.

## Build and test

Requires Theos and an iOS toolchain on macOS:

```sh
make clean
make
```

Host tests for the 32-bit cheat core (no Xcode needed; needs a 32-bit compiler):

```sh
gcc-13 -m32 -std=c11 -Wall -Wextra -O2 -I. \
  Cheats.c tests/test_cheats.c -o /tmp/test_cheats
/tmp/test_cheats
```

The tests cover: no-pipe freezing and reseed, god-mode collision repair and
disable, infinite-score gating on title/game-over, high-score file round-trips
(including repeated enable/disable), all-toggle reset, and gap detection.

CI builds on `macos-15` and publishes a `fbios-latest` release with the
`.dylib` (`.github/workflows/build.yml`). The dylib is unsigned; on a
jailbroken/rootless device Substrate/ElleKit loads it, no code signing needed.

## Limits

* The tweak must be injected into an app you own or are authorized to modify
  (jailbreak/rootless, or a patched build of your own copy).
* The SpriteKit path assumes pipe nodes are identifiable by name containing
  “Pipe” or physics category bit 4. If the target uses a different naming
  scheme, the panel reports “hook required” rather than guessing.
* File writes require a writable app container; on a stock read-only bundle the
  status line reports the failure and the in-memory original remains.
* This is not a DRM/payment bypass and does not touch other apps.
* The legacy 1.2 build is 32-bit and will not launch on iOS 14+; the arm64
  build is for the SpriteKit mod target.

## Design

See `DESIGN.md` for the design research, layout, states, the force-close
analysis, and the full cheat surface from the 1.2 decompilation. See
`design/mockup.html` for the visual reference and `design/ICON_CREDITS.md` for
the Flaticon attribution.

## Research notes

* Matching reconstruction: `6a6179/flappy-bird-decomp` (181 functions,
  ARMv7/ARMv7s, byte-for-byte `__text`), including `gameplay.c`,
  `renderer_atlas.c`, `view.m` (`score.dat`), and the assembly listings used
  for the hook offsets.
* `score.dat` is two native int32 values: `best`, `plays` (`view.m`).
* `atlas.txt` records are `name width height u v du dv` (seven fields), not
  three-field positions.
* Prior art for Theos tweaks against this game exists (e.g. FlappyHats for
  iOS 6), which confirms the tweak/deb route for the legacy build.