# flappybird-ios

A Theos tweak for Flappy Bird with a floating “Flappy Mods” panel. Each toggle
captures the value it changes and restores it when switched off; **Reset all**
returns every captured value to the default. The panel is a bottom sheet with
icons, one-line explanations, an active-count pill, and an honest status line.

> The current build is arm64 and uses the SpriteKit scene/score-label path. The
> 32-bit ARMv7 cheat core (`Cheats.c`) is separate and is covered by host tests;
> see “Two targets” below.

## GUI behaviour

* Floating 56 pt bird button in the bottom-right, above the home indicator, with
  an active-count badge. It hides while the panel is open.
* Bottom sheet: 12 pt side margins, 22 pt corners, dark material (solid under
  Reduce Transparency), 2 px cyan→violet accent bar, hairline border, soft
  shadow. Width is screen-aware (max 420 pt, 260 pt floor).
* Header: 32 pt bird mark, 17 pt title, subtitle, status pill (“N active”/
  “idle”), and a minimize button. The title has a slow hue/pulse; motion is
  instant under Reduce Motion.
* Four 58 pt rows: 30 pt icon tile, 14 pt name, 10.5 pt explanation, 8 pt state
  dot, 60 pt switch. Active rows get a teal tint and a light icon.
* Footer: “Reset all” and a two-line status line (green = restored, cyan = on,
  amber = hook required, red = write failure).
* Open/close use a damped spring (instant under Reduce Motion) and a light
  haptic. Toggles persist under the `fbios.*` keys.
* A 0.5 s sync timer only discovers new pipe nodes (new rounds) and refreshes
  the score label. It does **not** rewrite existing physics bodies or assets.

## Cheats and restore behaviour

| Toggle | Active behaviour | Off / reset behaviour |
| --- | --- | --- |
| No Pipes | Tracks existing and new pipe nodes; hides them and clears `collisionBitMask` | Restores each node’s original `hidden` and collision mask; new nodes continue to be tracked |
| God Mode | Clears pipe collision masks | Restores masks; if the bird is inside a pipe body, reseeds a valid formation ahead of the bird so the next frame cannot instantly kill |
| Infinite Score | Pins the score label to `INF` | Restores the captured label text |
| High Score | Reads `score.dat` (int32 best, int32 plays) and `NSUserDefaults“bestScore”`, stores the originals, writes `INT32_MAX` | Restores both the file and defaults to the captured originals |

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
`design/mockup.html` for the visual reference.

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