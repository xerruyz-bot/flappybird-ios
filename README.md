# flappybird-ios

A Theos tweak for Flappy Bird with a floating “XERX” panel. Nine toggles, each
capturing/restoring what it changes; **Reset all** returns every captured value.
The panel is a bottom sheet with Flaticon/inline icons, one-line explanations,
an active-count pill, per-cheat progress bars, and an honest status line.

> Current target: `org.brandonplank.flappybird` **4.5**, arm64 Swift/SpriteKit
> (decrypted IPA, min iOS 16). The 32-bit ARMv7 `Cheats.c` is the legacy 1.2
> core, covered by host tests but not the target of this IPA. See
> [ANALYSIS_SWIFT_45.md](ANALYSIS_SWIFT_45.md) for the recovered offsets and
> the real vs display-only breakdown.

## GUI behaviour

* Floating 56 pt circular bird button in the bottom-right, above the home
  indicator, with an active-count badge and a dark 44 pt inner disc. It hides
  while the panel is open and is the only way back in when minimized.
* Bottom sheet: 12 pt side margins, 22 pt corners, dark material (solid under
  Reduce Transparency), animated 2 pt green-free rainbow border, 1 pt rainbow
  divider, hairline border, soft shadow. Width is screen-aware (max 420 pt,
  280 pt floor); height is 572 pt by default and resizes to a 620 pt maximum,
  clamped to the available screen.
* Header: 36 pt bird mark, 20 pt animated glitch “XERX” title, status pill
  (“N active”/“idle”), and a minimize button. The title has a red/cyan glitch
  slice plus a slow hue/pulse; motion is instant under Reduce Motion.
* Nine 48 pt rows: 34 pt icon tile, 14 pt name, 10.5 pt explanation, 8 pt state
  dot, 60 pt switch, and a 4 pt rainbow progress track at the bottom that
  sweeps left-to-right while the cheat is on. Active rows get a teal tint and a
  light icon; off rows hide the progress bar.
* Footer: “Reset all” and a two-line status line (green = restored, cyan = on,
  amber = hook required, red = write failure).
* Resize handle: a 30 pt round lower-right grip with a yellow triangle. The
  panel clamps to 280–420 x 572–620 pt (or the smaller screen limit).
* Open/close use a damped spring (instant under Reduce Motion) and a light
  haptic. Toggles persist under the `fbios.*` keys.
* A 0.5 s discovery sync adds new physics nodes (pipes in later rounds) and
  re-applies the current toggles. A 0.1 s advanced tick writes the fly/speed/
  gap/freeze state. Neither replaces physics bodies or rewrites assets.

## Cheats and restore behaviour

| Toggle | Active behaviour | Off / reset behaviour |
| --- | --- | --- |
| No Pipes | Hides pipe halves **and** score triggers (physics categories 4/8) and clears their collision masks. Hiding the triggers also stops scoring. | Restores each node’s original `hidden` and collision mask; new nodes are tracked. |
| God Mode | Clears collision masks on every discovered physics node (bird, ground, pipes, triggers). Contact masks stay, so scoring still works. | Restores all masks. |
| Infinite Score | Writes the real Int64 score at `GameScene+0x08` to 2,000,000,000 every 0.1 s and sets the score label to `INF`. `handleScore` keeps incrementing; re-pinning prevents overflow and feeds the result board/high score. | Restores the captured score and label. |
| High Score | Writes `INT32_MAX` to `NSUserDefaults` key `"bestScore"` (the key `ResultBoard.setBestScore:` uses); legacy `score.dat` snapshot kept for compatibility. | Restores both the defaults and the file. |
| Fly | Every 0.1 s sets the bird’s `physicsBody.velocity` to `(0, 320)` using the bird at `GameScene+0x0e0`. | Stops writing; physics takes over. |
| Speed | Every 0.1 s subtracts 10 pt from the `pipes` container’s `position.x` (`GameScene+0x0d8`), additive to the game’s scroll. | Stops subtracting. |
| Big Gap | Discovers pipe-pair containers under `pipes`; each pair has two category-4 sprites. Captures local positions, shifts upper +26 / lower −26, appends new pairs, preserves existing bases. | Restores base positions and clears the pair list. |
| Auto-flap | Every 0.3 s (3rd 0.1 s tick) sets the bird’s velocity to `(0, 220)`. | Stops writing. |
| Freeze | Sets `SKScene.isPaused = YES`; restores the previous value on off. | Restores `isPaused`. |

**What is real vs display-only:** all nine act on the real 4.5 runtime — node
visibility/collision masks, the actual Int64 score, `NSUserDefaults`, physics
velocity, the pipes container position, and the scene pause flag. The legacy
`Cheats.c` 1.2 core also has real engine cheats but is not wired into the arm64
build. The arm64 offsets are from this exact 4.5 binary; an app update can
change Swift layout. Fly/Speed/Big Gap use 0.1 s writes and are not device-tested
in this environment: if the game overwrites bird velocity or the pipes position
every frame, they need the scene `update` hook instead. The score label is found
by scanning for the topmost numeric label above mid-screen; the internal score
is correct regardless. No Pipes hides the score triggers, so it scores 0; God
Mode leaves contact masks, so it still scores. If the backend is not ready the
status says “hook required” instead of pretending a toggle worked. See
[ANALYSIS_SWIFT_45.md](ANALYSIS_SWIFT_45.md) for offsets, verification and
limits.

## Two targets

* **4.5 arm64 Swift/SpriteKit (current):** the panel manages `SKSpriteNode`
  pipes/triggers, the `GameScene` score/bird/pipes offsets, `NSUserDefaults`,
  and the scene pause. This is the path that loads in the current build.
* **Legacy 1.2 ARMv7/ARMv7s (OpenGL ES 2):** `Cheats.c` implements no pipes,
  god mode, infinite score and high score against the reconstructed
  `Game`/atlas structs (`game_frame` at 0x10b18 ARMv7 / 0x10ba0 ARMv7s,
  `engine_schedule` at 0xe754). It is a pure C core with pre/post frame hooks
  and `score.dat` persistence. A device build must install the `game_frame`
  hook after verifying the instruction signature for the exact IPA; do not hook
  an unverified address. It is not the target of the 4.5 IPA.

## Build and test

Requires Theos and an iOS toolchain on macOS:

```sh
make clean
make
```

Host tests for the 32-bit legacy core (no Xcode needed; needs a 32-bit compiler):

```sh
gcc-13 -m32 -std=c11 -Wall -Wextra -O2 -I. \
  Cheats.c tests/test_cheats.c -o /tmp/test_cheats
/tmp/test_cheats
```

The legacy tests cover no-pipe freezing/reseed, god-mode repair/disable,
infinite-score gating, high-score file round-trips, all-toggle reset, and gap
detection. The arm64 tweak is compiled by GitHub Actions on `macos-15`; that is
the real compile check for the Swift-path code (no iOS SDK in this Linux
environment). CI publishes a `fbios-latest` release with the `.dylib`. The
dylib is unsigned; on a jailbroken/rootless device Substrate/ElleKit loads it.

## Limits

* The tweak must be injected into an app you own or are authorized to modify
  (jailbreak/rootless, or a patched build of your own copy).
* The SpriteKit path assumes the 4.5 offsets and pipe/score-trigger physics
  categories (4/8). If the target changes, the panel may write the wrong memory
  or report “hook required”; re-run the analysis for a new build.
* Fly/Speed/Big Gap are timer/velocity/position based; a game that overwrites
  those values every frame can defeat them. Freeze, No Pipes, God Mode, Infinite
  Score and High Score act on properties/masks that are not frame-rewritten.
* File writes require a writable app container; on a stock read-only bundle the
  status reports the failure and the in-memory original remains.
* This is not a DRM/payment bypass and does not touch other apps.
* The legacy 1.2 build is 32-bit and will not launch on iOS 14+; the arm64
  build is for the 4.5 Swift target.

## Design and research

* `DESIGN.md` — layout, states, force-close analysis, and the full 1.2 cheat
  surface.
* `ANALYSIS_SWIFT_45.md` — the 4.5 arm64 analysis: IPA metadata, symbols,
  offsets, cheat mapping, verification, limits.
* `CHEATS_RESEARCH.md` — the 1.2 decompilation research and source links.
* `design/mockup.html` — visual reference; `design/ICON_CREDITS.md` — Flaticon
  attribution.
* Matching reconstruction: `6a6179/flappy-bird-decomp` (181 functions, ARMv7/
  ARMv7s, byte-for-byte `__text`), including `gameplay.c`,
  `renderer_atlas.c`, `view.m` (`score.dat`), and the assembly listings used for
  the 1.2 hook offsets.
* `score.dat` is two native int32 values: `best`, `plays` (`view.m`).
* `atlas.txt` records are `name width height u v du dv` (seven fields), not
  three-field positions.