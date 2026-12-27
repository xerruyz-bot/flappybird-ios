---
name: flappybird-tweak
description: Use when changing the Flappy Bird 4.5 tweak or its build.
version: 1.0.0
author: Hermes Agent
license: MIT
metadata:
  hermes:
    tags: [ios, reverse-engineering, theos, tweak, flappy-bird, spritekit, swift, ci]
---

# flappybird-tweak — XERX Flappy Bird 4.5 handoff

## When to Use

Use this skill when working in `xerruyz-bot/flappybird-ios` on the arm64
Theos tweak for Flappy Bird **4.5** (Swift/SpriteKit), including cheat logic,
node masks/score label/pipe actions, the XERX GUI/dock, builds, releases, and
verification. Also load the generic `ios-tweak-reverse-engineering` skill when
you need the broader REA/hook workflow; this skill is the project-specific
layer.

**Scope / authorization:** target the user's own app/build and the user's
private repo. This is not a DRM/payment bypass and does not touch other apps.
Do not redistribute target assets or the IPA, do not build detection defeats against
software the user does not control, and do not apply this to another person's
app/account. The target is the user's own Flappy Bird build; the repo is
private/authorized.

## Quick start

1. Read `COMPLEX_REPORT.md` in the repo (the long-form evidence/handoff) and
   `ANALYSIS_SWIFT_45.md` for the symbol/offset table. This SKILL.md is the
   agent workflow; the skill reference
   `skills/flappybird-tweak/references/complex-report.md` carries a copy of
   the full report.
2. Check `git status`/`git log` and the current source HEAD. The last code
   commit is `9f553ad`; this report/skill is a docs-only commit on top of it
   (no dylib change). If source changed, note the new commit/build/run.
3. For any cheat change, run the dump-first workflow below. Do not implement
   from memory, another game version, or a remembered hex.
4. Build/CI: local macOS/Theos `make clean && make`; or, because the workflow
   is `workflow_dispatch`-only (a push does not build), use the repo helper
   `python3 scripts/push_and_build.py --commit-message "Update tweak"` (it
   cleans old runs, commits/pushes unless `--no-commit`, dispatches `build.yml`,
   waits, and prints the dylib URL) or manually `git push origin main` then
   `gh workflow run build.yml --ref main`, `gh run watch <id> --exit-status`.
   Read failures with `gh run view <id> --log-failed`. Docs-only changes do
   not need a dylib rebuild; source changes must rebuild and republish/verify
   `fbios-latest`.
5. Test/verify: the arm64 tweak is CI compile-verified, not device-tested here.
   On device, exercise on/off, play/reset, new pipes, reset/recreate, toggle
   combinations, kill/relaunch, orientation/background, and the minimized/dock
   state. Send logs/status/sequence for failures. A green build is not runtime
   proof.

## Current state checkpoint

- Source HEAD at this report: `9f553ad` (“Remove unused GUI helpers to satisfy
  -Werror”). The report/skill/README docs are added after it; source/dylib is
  unchanged by those docs-only commits.
- Last verified build: run `52130809870`, green, for `9f553ad`. It compiled
  `FlappyBirdIOS.mm`, linked/stripped/signed, collected the artifact, and
  published/updated `fbios-latest`.
- Release asset: `flappybird_ios.dylib`, 286,872 bytes, sha256
  `3b7805b2c0efddd5e5deae681ee00cd32167845c404b75e214268069d2c3f801`; the
  run artifact hash matched. The dylib is unsigned; intended for a
  jailbroken/rootless device with Substrate/ElleKit or a patched injected build
  of the user's own app.
- Push helper: `scripts/push_and_build.py` (tracked; updated with `--repo`,
  `--no-commit`, `--commit-message`). It cleans old runs, commits/pushes
  unless `--no-commit`, dispatches `build.yml`, waits, and prints the dylib
  URL. A push alone does not trigger the workflow; use the helper or
  `gh workflow run build.yml --ref main`.
- Nine toggles: No Pipes, God Mode, Infinite Score, High Score, Fly, Speed,
  Big Gap, Auto-flap, Freeze. Each captures/restores its changes; **Reset all**
  restores everything. Minimized state is a 164×40 docked bottom pill
  (bird glyph/`XERX`/`»`), **no floating circular button**. Panel: cyber glass,
  single cyan accent, safe-area aware, 260–420 pt width, up to 620 pt height,
  compact under ~520 pt available height, orientation/active relayout.
- Key fixes already in the code: God Mode bird masks `0x9` (not
  `collisionWas & 0x9`, which is `6 & 9 = 0`), obstacles `0`, triggers
  untouched, restore both masks; No Pipes clears pipe contact too; Speed sets
  each live pipe container's `action.speed` to 2.0 and restores 1.0; Infinite
  Score re-acquires/re-bases the score label across `resetScene`; restore
  restores contact masks as well as collision; `pruneSkNodes`/gap validation
  and the 0.1 s/0.5 s sync are in place.
- Not verified here: runtime on a device/emulator, the exact live
  offsets/categories for a different build, Speed action recreation, Freeze
  side effects, Big Gap's two-category-4-per-pair assumption, score-label
  re-acquisition across resets, and the GUI/dock visual layout. The user's
  crash was not reproduced. These are static/dump/CI results plus mitigations.

## Mandatory dump-first workflow

Treat every cheat as a hypothesis. Before editing, pin and dump:

1. **Target:** bundle id/version/build, IPA sha256, arch (arm64/arm64e),
   cryptid, stack (Swift/SpriteKit vs ObjC/Unity/Flutter vs legacy 1.2 ARMv7),
   min iOS, how it was obtained, and whether the user owns/authorized it. The
   current IPA is `org.brandonplank.flappybird.ipa`, sha256
   `76877101e96ffbcb2c1f39cce8c665de3645d0bf112834cb3956b49244463a32`,
   arm64, 895,488-byte Mach-O, `cryptid 0`, 4.5/build 1, min iOS 16. The
   legacy 1.2 target is different; do not carry its offsets/hook into 4.5.
2. **Owner/path:** class/selector or SKNode/physics property, the offset/
   accessor, the reset/recreate path, and the motion/action owner. Prefer the
   smallest source that answers the question: symbols/offset tables,
   disassembly, class dumps, and a one-line runtime log if available.
3. **Masks/categories:** list every body and its category/collision/contact
   bits. Derive the cheat's add/remove from the observed values. Check that
   any mask test evaluates nonzero on this build — e.g. `6 & 0x9 = 0` is a
   silent no-op. Contact requires both sides: clear the obstacle's collision
   and contact as needed while leaving sensors/triggers that score intact.
4. **Motion/action:** find what actually moves/animates the object. A parent
   transform may not scale per-child/per-container actions; patch the live
   container/action speed or the object's velocity, not an ancestor that does
   not own the motion. Re-apply when the world creates a new object.
5. **Reset/recreate:** check `resetScene`/round reset, new pipes/triggers,
   label replacement, and background/foreground. Re-acquire/re-apply or
   rebase state; do not depend on a node the reset path may remove.
6. **Shared mechanics:** audit every toggle/route using the same masks,
   movement action, score offset/label, gap pairs, or reset path; re-test each
   after a shared change. If two toggles share a property, derive the shared
   value from the active set and restore only the disabled toggle's snapshots
   (or derive from the full active set per the implementation).
7. **Implement minimally:** prefer masks/hidden/properties over replacing
   physics bodies or doing structural mutation; snapshot exact originals;
   restore on off/reset; cover new nodes/reset paths; add a visible status/log
   for missing targets; update docs/skill.
8. **Verify:** build/CI; exercise the exact path (toggle on/off, play/reset,
   new nodes, kill/relaunch, combinations, orientation/background); compare
   before/after values; update this skill/report. A green build is compilation,
   not runtime proof; do not claim device-tested without observation.

### Dump evidence quick table (full evidence in `COMPLEX_REPORT.md` §3.4)

| Function | Dump fact | Consequence |
| --- | --- | --- |
| `makeBird` 0x100006d70 | dynamic, category 1, collision/contact 6 (ground 2 + pipe 4), radius 1.5. | Bird masks exclude trigger bit 8; God Mode must set `0x9` and clear obstacles, not rely on 6. |
| `makeGround` 0x100006e68 | static, category 2. | Ground is an obstacle, not a pipe. |
| `makePipe` 0x10000e768 | static, category 4, contact 1, rectangle; no collision setter (default full). | Pipe halves are static cat-4 bodies; No Pipes hides/clears both masks; God clears them. |
| `makeScoreNode` 0x10000a59c | static, category 8, contact 1, collision 0, 4×4. | Score sensor; keep contact 1; never clear it or scoring breaks. |
| `handleScore` 0x10000b380 | loads `self+8`, adds 1, 1000 bonus, updates both labels, haptics. | Confirms Int64 score offset 8 and two labels; game keeps incrementing. |
| `resetScene` 0x100009244 | re-adds score labels, score 0, bird speed 1, bird physics dynamic false/velocity 0/collision 6, clears 0x5e8/0x5d8/0x5f0, sets 0x5d0=1, idle animation. | Reset can replace/reset the label/bird masks; reacquire/re-base/reapply; restore all. |
| `spawnPipe` 0x10000a2cc | container at 0x10005d000+0x1e0, two `makePipe` + one `makeScoreNode`, per-container `moveBy` sequence, pipes node is parent. | Pipes move by per-container actions, not the parent; Speed must set `container.action.speed` (old parent-position write was wrong). |
| `update` 0x100007470 | reads +0x5e0, calls `updateBirdRotation` only. | Bird velocity is not overwritten per frame; Fly/Auto-flap writes persist. |
| `didBegin` 0x10000d46c / `gameOver` 0x10000a6b4 | +0x5e0 guard; +0x5e8 dead guard; OR categories: bit 8 → handleScore, bit 4 with +0x5e8 clear → gameOver, bit 1 → ground collision; gameOver sets 0x5e8/0x5d8/0x5f0 and resets physics. | Death is the pipe/ground contact; God Mode must block 4/2 contacts while keeping 8 scoring. |
| Property tables | 0x10005f5b8=8 (score), 0x10005f6c0=216 (0xd8 pipes), 0x10005f6c8=224 (0xe0 bird). | Measured offsets: score +0x08, pipes +0x0d8, bird +0x0e0. |

Current cheat behavior (dump-derived, CI-verified, not device-tested):
No Pipes hides/clears cat-4 pipes on both masks and keeps bird/triggers;
God Mode sets bird `0x9`/obstacles `0`/triggers untouched and re-applies
every 0.1 s; Infinite Score writes 2,000,000,000 at +0x08 and `INF`,
re-acquiring/re-basing the label after reset; High Score writes
`INT32_MAX` to `NSUserDefaults` `"bestScore"` with a `score.dat` snapshot;
Fly sets bird velocity `(0,320)` every 0.1 s; Speed sets live container
`action.speed` 2.0/restore 1.0; Big Gap shifts two cat-4 sprites +26/−26 per
pair and restores bases; Auto-flap sets `(0,220)` every 0.3 s; Freeze sets
`scene.paused` and restores. Full matrix/restore details:
`COMPLEX_REPORT.md` §4.

## Implementation map / files

- `FlappyBirdIOS.mm`: the arm64 tweak. `SkNodeState` includes node pointer,
  `isTrigger`, `isBird`, `contactWas`, captured `hidden`/collision/contact;
  `MAX_SK_NODES` 256; 0.5 s discovery sync, 0.1 s advanced tick,
  `pruneSkNodes`, `logSceneDiag`, per-cheat warn statuses, `ensureScoreLabel`/
  `labelInScene`/`syncScoreLabel`, `setPipesActionSpeed` (KVC action lookup
  because this SDK/build did not expose `SKNode.action`/`actions`), God/No
  Pipes mask policy, `applyEnabledSkCheats`, `resetAll`, GUI/dock/observers.
  It is `.mm`/ARC; use `contactTestBitMask`, not `contactBitMask`.
- `ANALYSIS_SWIFT_45.md`: 4.5 symbols/offsets/§2.1 flow/§2.2 evidence/limits.
- `COMPLEX_REPORT.md`: this handoff (full build facts, stability risks,
  another-AI checklist). `README.md`: user-facing behavior/build/limits.
  `DESIGN.md`: UI/force-close/legacy research. `CHEATS_RESEARCH.md`: 1.2
  research/current arm64 behavior/sources.
- `Makefile`: arm64, `TARGET = iphone:clang:latest:14.0`, `FINALPACKAGE=1`,
  files `FlappyBirdIOS.mm Cheats.c`, ARC.
- `.github/workflows/build.yml`: `workflow_dispatch` only, `macos-15`, Theos,
  ldid, `make`, artifact, `fbios-latest` upload/clobber. A push does not
  build; trigger it explicitly with the helper or `gh workflow run`.
- `scripts/push_and_build.py`: tracked push/build helper; cleans old runs,
  commits/pushes (or `--no-commit`), dispatches, waits, prints the dylib URL.
  Run from the repo clone; it passes `--repo` to `gh` commands.
- `Cheats.c/.h` + `tests/test_cheats.c`: legacy 32-bit ARMv7 core/host tests;
  not wired into the arm64 path. Do not mix 1.2 offsets/hook into 4.5.
- Icons: in-repo `assets/flaticon`/`FlaticonImages.h` with
  `design/ICON_CREDITS.md`; keep new inline glyphs white/white-stroke and do
  not introduce an attribution-looking third-party icon.

Build pitfalls (actual CI fixes): `@`-prefixed string literals; ARC
`(__bridge void *)`/`(__bridge T *)` parenthesized casts; `scene.paused`
instead of `setIsPaused:`; KVC for SDK-hidden `SKNode.action`/`actions`;
`__block` for block-captured locals; `[UIFont fontWithName:@"Menlo" size:]`
instead of `monospacedBoldSystemFontOfSize:`; `NSSelectorFromString` +
`objc_msgSend` (include `<objc/message.h>`) or `NSInvocation` for
`beginGeneratingOrientationNotifications` (avoid `performSelector` leak under
`-Werror`); remove unused static helpers under `-Werror`; `contactTestBitMask`;
`gh release download` outside a clone needs `-R/--repo`; workflow is
dispatch-only. Full list: `COMPLEX_REPORT.md` §2.4.

## Verification / limits / what to send

Verified here: static/dump evidence; CI run `52130809870` green for
`9f553ad` (compile/link/collect/publish); release asset hash; legacy host
tests with a 32-bit compiler. Not verified: device/emulator runtime, live
offsets for another build, Speed action recreation, Freeze side effects, Big
Gap pair assumption, score-label re-acquisition across resets, GUI/dock
visual layout, and the user's crash (not reproduced). The tweak logs
`fbios diag ...` with bird/pipes/pipe children/triggers, bird mask, score,
and score label on relevant toggles; statuses include “hook required”,
“bird not found”, “pipes container not found”, “display only”, etc.

If something fails, send: app/iOS version, toggle sequence/timing, the panel
status, crash/device log if any, kill/relaunch and one-at-a-time results, and
the `fbios diag` output if available. Compare live masks/offsets to the dump;
do not guess. Test matrix: each toggle on/off; play/die/restart with Infinite
Score; Speed on/off across new pipes; God+No Pipes combinations and one-off
restore; kill/relaunch; orientation/background; minimized/dock/no floating
button. Do not upgrade “compiles” to “works”.

## Handoff checklist

1. Pin target/commit/build; read `COMPLEX_REPORT.md`, `ANALYSIS_SWIFT_45.md`,
   `README.md`, `DESIGN.md`, `CHEATS_RESEARCH.md`, and this skill.
2. Dump before changing: owner/path, offset/accessor, reset/recreate, motion
   owner, categories/masks on both sides, shared mechanics, and mask-math
   zero checks. Write down the evidence.
3. Implement minimally with snapshots/restores, new-node/reset coverage, a
   visible status/log, and shared-mechanic auditing. Avoid per-frame
   structural mutation and unverified hook addresses.
4. Build/CI: local `make clean && make` if available, else use the helper
   `python3 scripts/push_and_build.py --commit-message "Update tweak"` (or
   manual `git push origin main` + `gh workflow run build.yml --ref main`);
   watch/read failures; fix/push/rerun. Docs-only commits do not need a dylib
   rebuild; source changes must rebuild and verify `fbios-latest`.
5. Test on device (or report the exact limits if no device): toggle matrix,
   play/reset/new pipes/combinations/kill-relaunch/orientation-background/
   dock. Send logs/status/sequence; update docs/skill.
6. Update `COMPLEX_REPORT.md`, `ANALYSIS_SWIFT_45.md`, `README.md`, and this
   skill/reference to match the code; commit/push; keep the security/scope
   note verbatim; never claim runtime proof from a green build.

Do not: assume from another version; use unverified hook addresses; redistribute
the target/IPA/assets; build detection defeats for software the user does not
control; mutate physics bodies/structure every frame; or claim a green build
is runtime proof.

## References

- `COMPLEX_REPORT.md` — full handoff/evidence/stability/checklist.
- `ANALYSIS_SWIFT_45.md` — 4.5 symbols/offsets/§2.1 flow/§2.2 dump evidence.
- `README.md` — user-facing behavior/build/limits.
- `DESIGN.md`, `CHEATS_RESEARCH.md` — UI/legacy/1.2 research.
- `skills/flappybird-tweak/references/complex-report.md` — copy of the full
  report for the skill.
- Generic skill: `ios-tweak-reverse-engineering` (dump-first §2d, hook rules,
  verification/limits, failure patterns).
