# flappybird-ios

A Theos tweak for Flappy Bird with a dark cyber “XERX” panel. Nine toggles,
each capturing/restoring what it changes; **Reset all** returns every captured
value. The panel is a bottom sheet with inline icons, one-line explanations,
an active-count pill, and an honest status line. When minimized it becomes a
docked bottom pill (no floating circular button).

> Current target: `org.brandonplank.flappybird` **4.5**, arm64 Swift/SpriteKit
> (decrypted IPA, min iOS 16). The 32-bit ARMv7 `Cheats.c` is the legacy 1.2
> core, covered by host tests but not the target of this IPA. See
> [ANALYSIS_SWIFT_45.md](ANALYSIS_SWIFT_45.md) for the recovered offsets and
> the real vs display-only breakdown.

## Reports and handoff

* [COMPLEX_REPORT.md](COMPLEX_REPORT.md) — comprehensive handoff: target/binary
  facts, dump evidence, cheat matrix, build/CI/release, verification limits,
  stability risks, and a checklist for another AI.
* [skills/flappybird-tweak/SKILL.md](skills/flappybird-tweak/SKILL.md) — Hermes
  skill for this project; it carries a copy of the complex report in
  `skills/flappybird-tweak/references/complex-report.md`.

## GUI behaviour

* Minimized: a 164 x 40 docked pill at the bottom center (bird glyph, `XERX`,
  `»`) above the home indicator. There is no floating circular button and no
  pulse; tapping the pill reopens the panel.
* Panel: deep navy gradient, 1 pt cyan border, 18 pt corners, 12 pt side
  margins, width 260–420 pt, height up to 620 pt but clamped to the safe
  screen area. It uses `window.safeAreaInsets` (notch/home indicator) and a
  compact mode when the available height is under 520 pt: smaller header/footer
  and rows, and the two-line descriptions drop out so the switches stay usable.
  Orientation changes relayout the panel and dock.
* Header: monospaced `XERX`, 34 pt bird mark, active-count pill (`N active`/
  `idle`), and a minimize button. No glitch/rainbow layers; a subtle title hue
  pulse remains, instant under Reduce Motion.
* Nine rows (48 pt default, shrunk in compact mode): icon tile, name, optional
  one-line explanation, state dot, and a 60 pt switch. Active rows get a cyan
  tint/border; off rows are subtle. No progress tracks/sweeps.
* Footer: **Reset all** and a monospaced status line (cyan = on, amber = hook
  required, etc.), pinned to the bottom. The resize grip is hidden in compact
  mode/short heights.
* Open/close use a damped spring (instant under Reduce Motion) and a light
  haptic. Toggles persist under the `fbios.*` keys.
* A 0.1 s advanced tick and a 0.5 s discovery sync add new physics nodes. The
  cache prunes removed/deallocated nodes, Speed re-applies the per-container
  action speed, Big Gap pointers are validated, and Infinite Score re-acquires
  the score label when `resetScene` recreates it and re-bases the saved
  score/label. Neither path replaces physics bodies or rewrites assets.

## Cheats and restore behaviour

| Toggle | Active behaviour | Off / reset behaviour |
| --- | --- | --- |
| No Pipes | Hides pipe halves (physics category 4) and clears their collision/contact masks. The bird and the score triggers (category 8) stay active, so the run still scores as you pass the triggers. | Restores each node’s original `hidden` and both masks; new nodes are tracked. |
| God Mode | Keeps the bird/trigger contact by setting the bird’s `collisionBitMask`/`contactBitMask` to `0x9` (bird bit 1 + trigger bit 8) and clearing obstacle collision/contact. The score trigger’s own contact 1 still scores. This blocks the pipe/ground contact that calls `gameOver`. Re-applied every 0.1 s so pipes spawned later are covered. | Restores the bird's and obstacles' original masks/hidden states. |
| Infinite Score | Writes the real Int64 score at `GameScene+0x08` to 2,000,000,000 every 0.1 s and sets the score label to `INF`. `handleScore` keeps incrementing; re-pinning prevents overflow and feeds the result board/high score. | Restores the captured score and label. |
| High Score | Writes `INT32_MAX` to `NSUserDefaults` key `"bestScore"` (the key `ResultBoard.setBestScore:` uses); legacy `score.dat` snapshot kept for compatibility. | Restores both the defaults and the file. |
| Fly | Every 0.1 s sets the bird’s `physicsBody.velocity` to `(0, 320)` using the bird at `GameScene+0x0e0`. | Stops writing; physics takes over. |
| Speed | Sets every live pipe container's `action.speed` to 2.0. The 4.5 spawner runs a moveBy sequence on each container (the node owning the two category-4 sprites + score trigger), so this doubles the actual scroll; new containers are covered by the 0.1 s tick. | Restores each container's action speed to 1.0. |
| Big Gap | Discovers pipe-pair containers under `pipes`; each pair has two category-4 sprites. Captures local positions, shifts upper +26 / lower −26, appends new pairs, preserves existing bases. | Restores base positions and clears the pair list. |
| Auto-flap | Every 0.3 s (3rd 0.1 s tick) sets the bird’s velocity to `(0, 220)`. | Stops writing. |
| Freeze | Sets `SKScene.isPaused = YES`; restores the previous value on off. | Restores `isPaused`. |

**What is real vs display-only:** all nine act on the real 4.5 runtime — node
visibility/collision masks, the actual Int64 score, `NSUserDefaults`, physics
velocity, each pipe container’s action speed, and the scene pause flag. The legacy
`Cheats.c` 1.2 core also has real engine cheats but is not wired into the arm64
build. The arm64 offsets are from this exact 4.5 binary; an app update can
change Swift layout. Fly/Auto-flap/Big Gap use 0.1 s writes and are not
device-tested in this environment; Speed acts on the per-container action speed,
not a position write. The score label is re-acquired when `resetScene`
recreates it, and the infinite score writes only after the score label matches
the score slot. No Pipes hides/clears category-4 pipes (both masks) but leaves
the bird/triggers, so it still scores; God Mode sets the bird masks to 0x9 and
clears obstacle masks, so it scores and blocks the game-over contact. If the
backend is not ready the status says “hook required” instead of pretending a
toggle worked. See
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
last verified build was run `52130809870` (green) for commit `9f553ad`; the
release asset is `fbios-latest` / `flappybird_ios.dylib` (286,872 bytes,
sha256 `3b7805b2c0efddd5e5deae681ee00cd32167845c404b75e214268069d2c3f801`).
The workflow is `workflow_dispatch`-only, so a push does not build; trigger it
with `gh workflow run build.yml --ref main`. Docs-only commits do not change
the dylib; source changes must rebuild and republish/verify the release.

### Push and trigger the build

A push alone does not start the workflow. From the repo clone, use the helper:

```sh
python3 scripts/push_and_build.py --commit-message "Update tweak"
# options: --no-commit (clean tree), --ref main, --workflow build.yml,
#          --wait 600, --repo xerruyz-bot/flappybird-ios
```

It cleans old runs, commits/pushes (unless `--no-commit`), dispatches
`build.yml`, waits, and prints the dylib URL from `fbios-latest`. Manual
equivalent:

```sh
git push origin main
gh workflow run build.yml --ref main
gh run list --workflow build.yml --limit 1 --json databaseId,url,conclusion
gh run watch <id> --exit-status
# failure: gh run view <id> --log-failed
```

The script deletes old runs by design; use the manual path to keep run history.
The dylib is unsigned; on a jailbroken/rootless device Substrate/ElleKit loads it.

## Limits

* The tweak must be injected into an app you own or are authorized to modify
  (jailbreak/rootless, or a patched build of your own copy).
* The SpriteKit path assumes the 4.5 offsets and pipe/score-trigger physics
  categories (4/8). If the target changes, the panel may write the wrong memory
  or report “hook required”; re-run the analysis for a new build.
* Fly/Auto-flap/Big Gap are timer/velocity/local-position based and are not
  device-tested in this environment; Speed acts on the per-container action
  speed. If a future build rewrites bird velocity every frame or replaces the
  pipe containers/actions faster than the 0.1 s tick, those cheats need a hook
  into that update path. Freeze, No Pipes, God Mode, Infinite Score and High
  Score act on properties/masks that are not frame-rewritten.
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
* `COMPLEX_REPORT.md` — comprehensive handoff: target/binary facts, dump
  evidence, cheat matrix, build/CI/release, verification limits, stability
  risks, and a checklist for another AI.
* `skills/flappybird-tweak/SKILL.md` — Hermes skill for this project, with a
  copy of the complex report in
  `skills/flappybird-tweak/references/complex-report.md`.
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