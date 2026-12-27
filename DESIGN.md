# XERX — design research and redesign

## Why the old panel felt basic

The first version was a single centered glass card with a one-line title and four
identical switch rows. It had no hierarchy, no explanation of what a toggle did,
no persistent state indication beyond the switch itself, and no recovery path
when the target did not support a cheat. It also used a 0.4 s timer to re-apply
changes to live SpriteKit nodes on every tick — the likely cause of the force
close when “No Pipes” was enabled.

The redesign treats the panel as a small settings surface for a live game, not a
generic card: one decision per row, the effect named in plain language, the
state visible, and the default always one tap away.

## Design principles

1. **Effect, not mechanism.** Labels are “No Pipes”, “God Mode”, “Infinite
   Score”, “High Score” — never “patch atlas”, “hook required” or a variable
   name. The subline explains the player-visible result.
2. **State is never implied only by a switch.** Active rows get a tinted
   background, a light icon, and a status dot; the header pill counts active
   cheats. A disabled row still shows whether the target supports it.
3. **Default is recoverable.** Every toggle stores the original value it changed
   (hidden/collision bitmask, score label text, score.dat contents). Turning it
   off restores those exact values; “Reset all” restores every captured value.
4. **No hidden per-frame mutation.** The old 0.4 s timer re-applied mutations to
   every pipe on every tick. The new 0.5 s sync only discovers *new* pipe nodes
   (new rounds) and refreshes the score label. Existing nodes are not re-written.
5. **Native feel.** 44 pt-class touch targets, 8/16/24/58 pt spacing, 16–22 pt
   radii, 1 pt hairlines, system font scale, haptics on toggle/open, and a
   floating button that stays in the thumb zone.
6. **Accessible by default.** Dynamic Type, Reduce Transparency (solid surface),
   Reduce Motion (instant panel), VoiceOver labels, and high-contrast states.
7. **Honest failures.** If the target is not a supported SpriteKit game (or the
   legacy ARMv7 hook is unavailable), the panel says “hook required” rather
   than pretending a toggle is active.

## Layout

```
┌──────────────────────────────┐
│  ▣ XERX           [2 active] − │
│    4 toggles · status · progress │
│                              │
│  GAMEPLAY                    │
│  ▌ ▣ No Pipes     Pipes stay  [✓]◑│
│    off-screen                │
│  ▌ ▣ God Mode     No pipe collisions[✓]◑│
│    ground can still kill            │
│    ▣ Infinite Score label INF  ◑│
│    display only                    │
│    ▣ High Score  score.dat +     ◑│
│    defaults                       │
│                              │
│  Reset all        immediate · off restores defaults │
└──────────────────────────────┘
```

* Floating button: 56 pt circular, bottom-right above the home indicator,
  rainbow gradient with a 44 pt dark inner disc and bird glyph, active-count
  badge. It hides while the panel is open.
* Panel: bottom sheet, 12 pt side margins, 22 pt corners, translucent dark
  material (solid under Reduce Transparency), animated 2 pt green-free rainbow
  border, 1 pt rainbow divider, hairline border, soft shadow. There is no top
  accent bar. Width is screen-aware (max 420 pt, 280 pt floor); height defaults
  to 382 pt and can resize to 620 pt, clamped to the screen.
* Header: 36 pt bird mark, 20 pt animated glitch “XERX” title (red/cyan slices),
  11 pt subtitle, status pill, close button. The title also has a slow
  hue/pulse; Reduce Motion freezes the glitch.
* Rows: 58 pt, 16 pt corner radius, 34 pt icon tile with a 22 pt Flaticon glyph,
  14 pt name, 10.5 pt subline, 8 pt status dot, 60 pt switch, and a 4 pt
  rainbow progress track at the bottom. Active rows use a teal tint and a light
  icon; inactive rows hide the progress bar.
* Resize handle: 30 pt round lower-right grip with a yellow triangle; drag to
  resize, with the handle pinned to the bottom-right corner. The panel clamps
  to 280–420 x 382–620 pt (or the smaller screen limit).
* Footer: “Reset all” plus a two-line status line. Status color: green for a
  confirmed restore, cyan for on, amber for unsupported/hook required, red for
  a write failure.

## Research notes

* iOS mod menus generally use a floating compact button + a temporary panel,
  not a full-screen replacement, so the player can return to the game quickly.
* System materials and dynamic colors are preferred over hard-coded gradients
  for text; gradients are reserved for the mark/progress. This design follows
  that rule.
* 44 pt targets and 8 pt minimum spacing are the iOS baseline; the rows are 58 pt
  to fit a two-line subline without shrinking the tap target.
* A status line is more useful than a toast for persistent cheat state because
  the panel may sit open while the game runs.

## States and semantics

| State | Visual | Meaning |
| --- | --- | --- |
| Idle | Muted row, gray dot, pill “idle” | No cheats active |
| Active | Tinted row, light icon, green dot, pill “N active” | Cheat applied; original value captured |
| Hook required | Muted row, amber dot, switch off | Target/class not found; tap shows the reason in the status line |
| Error | Red status text | File write/restore failed; the previous value is still in memory |

Toggle behavior:

* **No Pipes** — existing and newly spawned pipe pairs are hidden and their
  collision mask is cleared. Off restores each node’s original hidden state and
  collision mask. New nodes are picked up by the 0.5 s sync.
* **God Mode** — same node management, collision mask cleared for pipes. Off
  restores masks; if the bird is inside a pipe body, the pipes are reseeded ahead
  of the bird so the first post-toggle frame cannot kill the player instantly.
* **Infinite Score** — the score label is pinned to “INF” while active and
  restored to the captured text off. The underlying score is not otherwise
  modified in the SpriteKit path.
* **High Score** — reads `score.dat` (int32 best, int32 plays) and
  `NSUserDefaults“bestScore”`, stores the originals, writes
  `INT32_MAX`, and restores both on off. If the file does not exist, the
  defaults value is used as the original.
* **Reset all** — every switch off, every node restored, score label restored,
  score.dat restored, pill/idle/status updated.

## Force-close investigation

The previous implementation scheduled an `NSTimer` every 0.4 s that walked the
whole scene and wrote `node.physicsBody = nil` / `node.alpha = 0` on pipes.
Repeated structural mutation of nodes that SpriteKit is simulating is a
plausible crash source, and disabling did not restore the values. The new code:

* does not remove physics bodies (only `collisionBitMask`, restored per node);
* does not re-apply to existing nodes on every tick;
* only adds nodes that are not already tracked;
* restores captured values on every off/reset path;
* has no asset rewrite while the game is running (the old `atlas.txt` patcher
  only matched 3-field lines; the real file has 7 fields, so it was also a
  no-op that rewrote the bundle for no benefit).

Remaining runtime verification: the exact device/IPA that force-closed should be
launched, each toggle enabled and disabled in sequence, and the crash log
checked. The core logic is covered by `tests/test_cheats.c` on a 32-bit host.

## Cheat surface researched from the 1.2 engine

The matching decompilation (`6a6179/flappy-bird-decomp`) shows the real game is
an OpenGL ES 2.0 engine, not SpriteKit, with these relevant surfaces:

| Cheat | Engine mechanism | Notes |
| --- | --- | --- |
| No pipes | `pipe_x[0..2]` and `draw_pipe_pair`; `check_pipe_pair` | Freezing the x triple off-screen is the safe runtime form; asset patches also exist |
| God mode | `collide()` / `check_collisions()`, `bird->hit`, `speed`, `EventGameOver` | The C core neutralizes the post-frame collision and drops the queued game-over event; pipe-only in the arm64 UI |
| Infinite score | `engine.score` incremented in `scroll_pipes`; `engine_output_score` | C core increments per playing frame and updates `best_score`; the arm64 UI only pins the visible label (display only) |
| High score | `score.dat` two int32 (`best`, `plays`) read in `view.m`, written on `ReportScore` | The C core round-trips this file; the arm64 UI also writes `NSUserDefaults` `bestScore` |
| Fly / no gravity | `bird->gravity`, `bird->velocity`, `bird_update` | Not implemented in the current SK UI; a future ARMv7 hook can zero gravity |
| Speed | `Game.speed` (base 2), `scroll_pipes` | Future hook: scale speed and restore |
| Big gap | `PipeGap`/pipe y positions | Future hook: larger collision gap |
| Auto-flap | `bird_flap` | Future hook: periodic flap |
| Freeze | `speed = 0` | Future hook: pause/resume with restore |

The current build is the SpriteKit-mod path (the panel works and toggles load),
so it uses scene nodes/score label + `score.dat`. The C core is kept for the
legacy ARMv7 binary and is covered by host tests. See
[CHEATS_RESEARCH.md](CHEATS_RESEARCH.md) for the 1.2 file-edit methods, the
arm64 display-only limits, and the LiveContainer/32-bit situation.

## Files

* `FlappyBirdIOS.mm` — panel, SK node management, score label, high-score
  snapshot/restore, reset-all, sync timer.
* `Cheats.c/.h` — 32-bit ARMv7 cheat core (no pipes/god/infinite/high score)
  with frame pre/post hooks and file persistence.
* `tests/test_cheats.c` — host tests for enable/disable, collision repair,
  infinite-score gating, and high-score round-trips.
* `design/mockup.html` — visual reference for the new panel.