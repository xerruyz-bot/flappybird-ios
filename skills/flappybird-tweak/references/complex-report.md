# Flappy Bird 4.5 XERX tweak — complex handoff report

> **Status:** dump-derived implementation, CI build-verified, **not device-tested**.
> This report is written so another AI agent can understand the target, the
> implementation, the build/release path, and the limits without guessing.
>
> **Security / scope:** This is not a DRM/payment bypass and does not touch
> other apps. The target is the user's own Flappy Bird app/build and the
> user-authorized repo. Do not redistribute target assets, do not build
> detection defeats against software the user does not control, and do not
> apply this to another person's app or account.
>
> **Current source HEAD:** `9f553ad` (the last code commit). This report and
> the project skill are docs-only commits on top of that; they do not change
> the dylib. If source changes, rebuild and re-verify the release. The last
> verified build was run `52130809870` (green) for `9f553ad`; the release
> asset is `fbios-latest` / `flappybird_ios.dylib`, 286,872 bytes, sha256
> `3b7805b2c0efddd5e5deae681ee00cd32167845c404b75e214268069d2c3f801`.

## 0. If you are another AI: read this first

1. Read this report, then [`ANALYSIS_SWIFT_45.md`](ANALYSIS_SWIFT_45.md) for
   the symbol/offset table and [`README.md`](README.md) for the user-facing
   behavior. [`DESIGN.md`](DESIGN.md) covers the UI/force-close history;
   [`CHEATS_RESEARCH.md`](CHEATS_RESEARCH.md) covers the legacy 1.2 target.
2. Do **not** change a cheat from memory or from another game version. Treat
   every mechanism as a hypothesis until you pin the target and dump the
   actual function/masks/offsets/reset path. The project skill
   [`skills/flappybird-tweak/SKILL.md`](skills/flappybird-tweak/SKILL.md) is
   the agent-facing workflow; this document is the long-form evidence.
3. Before editing, answer:
   - What is the exact target (bundle id, version, build, IPA sha256, arch,
     cryptid, Swift/ObjC/Unity/Flutter)?
   - What is the owner/selector/node/property, the offset/accessor, the
     reset/recreate path, and the motion/action owner?
   - What are the category bits and collision/contact masks on every side?
   - Does the proposed mask test evaluate nonzero on this build? A test like
     `collisionWas & 0x9` with a real collision of 6 is silently 0.
   - What shared mechanic do other toggles use (masks, action speed, score
     offset, score label, gap pairs, reset scene), and how will toggling both
     behave?
   - What will be restored, when, and how will newly spawned nodes be covered?
4. After editing: build/CI, exercise the exact path (toggle on/off, play,
   reset, new nodes, toggle combinations, kill/relaunch), and compare
   before/after values. A green build is compilation, not runtime proof. No
   device is available in this Linux environment, so runtime results must be
   reported as unverified until observed on the user's device.
5. Update this report and the skill when the implementation changes; do not
   leave the repo docs claiming something the code does not do.

## 1. Executive summary

The repo is a Theos tweak for the user's Flappy Bird **4.5** arm64
Swift/SpriteKit build, packaged with a dark cyber “XERX” panel. It has nine
toggles: No Pipes, God Mode, Infinite Score, High Score, Fly, Speed, Big Gap,
Auto-flap, and Freeze. Each captures/restores what it changes; **Reset all**
restores every captured value. The minimized state is a docked bottom pill
(164×40, bird glyph/`XERX`/`»`), **not** a floating circular button. The
panel is responsive, safe-area aware, compact on short screens, and uses a
single cyan cyber accent rather than the old rainbow/glitch decorations.

The 4.5 target is not the 2013 OpenGL ES 2 game. It is an arm64 Swift/
SpriteKit rebuild with `GameScene.sks`, min iOS 16, bundle id
`org.brandonplank.flappybird`, and an already-decrypted IPA (`cryptid 0`).
The legacy 1.2 ARMv7/ARMv7s `Cheats.c` core is host-tested but is **not**
wired into the arm64 build; it needs a verified `game_frame` hook for a
specific IPA, and old 1.2 offsets must not be carried over.

The most important dump-derived fixes in the current build are:

- **God Mode:** the old `collisionWas & 0x9` was `6 & 9 = 0` because the real
  bird collision/contact mask is 6 (ground bit 2 + pipe bit 4). That would
  have dropped the bird's contacts entirely. The current code sets the bird's
  collision/contact to `0x9` (bird bit 1 + trigger bit 8), clears obstacle
  collision/contact, leaves category-8 triggers untouched, and restores both
  masks. This preserves scoring through the trigger contact while blocking
  the pipe/ground contact that calls `gameOver`.
- **No Pipes:** it hides/clears category-4 pipes **and** their contact mask,
  not just collision; restoring both is required because the bird's contact
  6 could otherwise still pair. New pipes are re-applied every 0.1 s and
  pruned.
- **Speed:** the old `-10 pt` on the parent `pipes` node did not scale the
  pipes. The dump shows `spawnPipe` builds a `moveBy` sequence on each
  container (the node owning two category-4 sprites plus a category-8
  trigger), and the parent pipes node is only the parent. The current code
  sets each live container's `action.speed` to 2.0 and restores 1.0; new
  containers are picked up by the 0.1 s tick.
- **Infinite Score/reset:** `resetScene` re-adds the score labels, resets
  score/bird/physics and clears the game-over guard. The tweak re-acquires
  the score label when it is replaced and re-bases the saved score/label for
  the new round, so it does not pin a stale label or restore an old score on
  disable. The restore path also restores contact masks, not only collision
  masks.
- **Stability:** `pruneSkNodes`, gap-pair validation, the 0.1 s advanced
  tick, the 0.5 s discovery sync, and no per-frame structural mutation
  (no physics-body replacement) are in place. The user's crash was not
  reproduced here; these are hypotheses/mitigations, not a device proof.

**Build/release:** the arm64 tweak is built by GitHub Actions on `macos-15`
(`workflow_dispatch` only — a push does not start it). The last green build
was run `52130809870` for commit `9f553ad`; the artifact/release
`flappybird_ios.dylib` hash is recorded above. A docs-only update does not
change the dylib; rebuild when source changes. The dylib is unsigned and is
intended for a jailbroken/rootless device with Substrate/ElleKit, or a patched
injected build of the user's own app.

## 2. Target, repository, and build facts

### 2.1 The target and the two engines

| Fact | Value |
| --- | --- |
| Bundle id | `org.brandonplank.flappybird` |
| Version/build | 4.5 / 1 |
| Min iOS | 16.0 |
| Device family | [1, 2] |
| Binary | arm64 Mach-O, 895,488 bytes |
| Encryption | `LC_ENCRYPTION_INFO_64` `cryptid 0` (already decrypted) |
| IPA sha256 | `76877101e96ffbcb2c1f39cce8c665de3645d0bf112834cb3956b49244463a32` |
| IPA size | 1,238,203 bytes |
| Stack | Swift/SpriteKit, `GameScene.sks`, `Actions.sks`, `Assets.car` |
| Not the target | 2013 1.2 OpenGL ES 2.0 ARMv7/ARMv7s game |

The repo contains the IPA (`org.brandonplank.flappybird.ipa`) and its hash is
recorded here so a future agent can prove the exact target. The IPA is the
user's own build/app and the repo is private/authorized; do not redistribute
it or its assets outside that boundary.

The legacy 1.2 path is reconstructed from
`6a6179/flappy-bird-decomp` (181 functions, byte-for-byte `__text`), with
`game_frame` at 0x10b18 ARMv7 / 0x10ba0 ARMv7s and `engine_schedule` at
0xe754. `Cheats.c` implements no-pipe freezing/reseed, god-mode repair,
infinite-score gating, high-score file round-trips, all-toggle reset, and gap
detection in host tests. It is pure C with pre/post frame hooks and
`score.dat` persistence. A device build must install the `game_frame` hook
only after verifying the instruction signature for the exact IPA; do not hook
an unverified address. It will not launch natively on iOS 14+ (32-bit), and
LiveContainer/LiveExec32 is experimental.

### 2.2 Repository map

| Path | Purpose |
| --- | --- |
| `FlappyBirdIOS.mm` | The arm64 tweak: SK node tracking, masks, score label, high score, action speeds, gap pairs, sync/prune, GUI/dock, reset, status/logs. |
| `ANALYSIS_SWIFT_45.md` | 4.5 binary analysis: metadata, symbols/offsets, cheat mapping, §2.1 runtime flow, §2.2 dump evidence, verification, limits. |
| `COMPLEX_REPORT.md` | This handoff report: executive summary, build/CI facts, dump evidence, implementation matrix, stability risks, verification, another-AI checklist. |
| `README.md` | User-facing summary, GUI behavior, cheat table, real vs display-only, build/test, limits, design/research links. |
| `DESIGN.md` | UI redesign rationale, layout/states, force-close investigation, legacy 1.2 cheat surface. |
| `CHEATS_RESEARCH.md` | 1.2 research, current arm64 behavior, testing notes, sources. |
| `FlaticonImages.h`, `assets/flaticon/*` | In-repo icon glyphs; `design/ICON_CREDITS.md` has attribution. Keep new inline glyphs white/white-stroke; do not introduce an attribution-looking third-party icon. |
| `design/mockup.html`, `design/README.md` | Visual reference/design notes. |
| `flappy/*.h` | Legacy reconstruction headers (`game_objects.h`, `gameplay.h`, `renderer.h`, `view_commands.h`). |
| `Cheats.c/.h`, `tests/test_cheats.c` | Legacy 32-bit ARMv7 core and host tests. Host test command below. |
| `Makefile` | arm64 Theos build: `ARCHS = arm64`, `TARGET = iphone:clang:latest:14.0`, `FINALPACKAGE = 1`, files `FlappyBirdIOS.mm Cheats.c`, ARC. |
| `.github/workflows/build.yml` | `build-dylib`, `workflow_dispatch` only, `macos-15`, Theos install/update, ldid, `make`, collect `dist/*.dylib`, upload artifact, publish/update `fbios-latest`. |
| `scripts/push_and_build.py` | Push/build helper: cleans old runs, commits/pushes (or `--no-commit`), dispatches `build.yml`, waits, and prints the `fbios-latest` dylib URL. Run from the repo clone; `--repo` is passed to `gh` commands; supports `--commit-message`, `--no-commit`, `--ref`, `--workflow`, `--wait`. |
| `org.brandonplank.flappybird.ipa` | The target IPA (sha256 above). Do not redistribute. |

### 2.3 Build, CI, and release

- Local build (macOS + Theos + iOS toolchain):
  ```sh
  make clean
  make
  ```
  The Makefile builds `flappybird_ios` for arm64 with ARC. The CI is the real
  compile check for the Swift-path code in this Linux environment.
- Host tests for the legacy 32-bit core (needs a 32-bit compiler):
  ```sh
  gcc-13 -m32 -std=c11 -Wall -Wextra -O2 -I. \
    Cheats.c tests/test_cheats.c -o /tmp/test_cheats
  /tmp/test_cheats
  ```
  The tests cover no-pipe freezing/reseed, god-mode repair/disable,
  infinite-score gating, high-score file round-trips, all-toggle reset, and
  gap detection. The 64-bit build intentionally compiles the legacy core to
  stubs.
- Workflow details: `on: workflow_dispatch` only; `permissions: contents: write`;
  `concurrency: flappybird-build` with cancel-in-progress; `runs-on: macos-15`;
  checks out, clones/updates Theos, runs `update-theos`, installs ldid, runs
  `make -j$(sysctl -n hw.ncpu)`, copies `dist/*.dylib`, uploads artifact
  `flappybird-ios-dylib`, and publishes/updates the `fbios-latest` release
  with `--clobber`. A push does **not** start this workflow; trigger it
  explicitly:
  ```sh
  gh workflow run build.yml --ref main
  gh run watch <run-id> --exit-status
  ```
  If the remote moved, `git pull --rebase origin main` before pushing (the
  remote had diverged once). Read a failure with
  `gh run view <id> --log-failed`, fix, push, rerun.
- Download/verify outside a git clone (the earlier `gh release download`
  failure was a missing `--repo`/clone):
  ```sh
  gh release download fbios-latest -R xerruyz-bot/flappybird-ios \
    --pattern '*.dylib' --dir /tmp/fbio_latest
  file /tmp/fbio_latest/*.dylib
  sha256sum /tmp/fbio_latest/*.dylib
  ```
  The last release asset was 286,872 bytes with sha256
  `3b7805b2c0efddd5e5deae681ee00cd32167845c404b75e214268069d2c3f801`;
  the run artifact hash matched. The dylib is stripped; use the build log,
  artifact hash, and source diff rather than a naive ASCII `strings` grep for
  status strings containing non-ASCII characters.
- Latest green build: run `52130809870`, commit `9f553ad`, “Remove unused
  GUI helpers to satisfy -Werror”. The build compiled `FlappyBirdIOS.mm`,
  linked/stripped/signed, collected, and published. This report/skill is a
  docs-only commit; the dylib source is unchanged.

### 2.3.1 Push and trigger the build (workflow_dispatch-only)

A push alone does not start the workflow. From the repo clone, use the helper
or the manual `gh` method.

Helper (default commits any changes as “Update tweak”; use `--no-commit`
after committing manually if the tree is clean):
```sh
python3 scripts/push_and_build.py --commit-message "Update tweak"
# options: --no-commit, --ref main, --workflow build.yml, --wait 600,
#          --repo xerruyz-bot/flappybird-ios
```
It cancels/deletes old runs, commits/pushes (unless `--no-commit`), dispatches
`build.yml`, polls for the new run, and prints the dylib URL from
`fbios-latest`. It is tracked in the repo and passes `--repo` to `gh` commands.
The manual equivalent:
```sh
git push origin main
gh workflow run build.yml --ref main
gh run list --workflow build.yml --limit 1 \
  --json databaseId,url,conclusion
gh run watch <id> --exit-status
# failure: gh run view <id> --log-failed
# download: gh release download fbios-latest -R xerruyz-bot/flappybird-ios \
#   --pattern '*.dylib' --dir /tmp/fbio_latest
```
The script deletes old runs by design; use the manual path if you want to keep
run history. Docs-only commits do not need a dylib rebuild; source changes must
rebuild/republish/verify the release.

### 2.4 Build pitfalls another AI will hit

These are the actual CI fixes made during this work; use them as a checklist.

- String literals in Objective-C arrays/strings need the `@` prefix; a plain
  C string is `error: string literal must be prefixed by '@'`.
- ARC disallows casting an Objective-C pointer to `char *`; bridge through
  `void *` with `(__bridge void *)` and cast back with `(__bridge T *)`
  (parenthesize the whole cast). `scene.paused` is getter-only; assign
  `scene.paused`, do not call `setIsPaused:`.
- This SDK/build did not expose `SKNode.action`/`actions` as compile-time
  properties; the tweak looks them up with KVC (`valueForKey:@"actions"` /
  `valueForKey:@"action"`) and checks `SKAction` before setting `speed`.
  Do not “simplify” it back to `container.action` unless you verify the SDK.
- Block-captured locals need `__block` when assigned inside the block (for
  example a trigger count in `logSceneDiag`).
- `monospacedBoldSystemFontOfSize:` is unavailable in the SDK; use
  `[UIFont fontWithName:@"Menlo" size:...]`.
- `beginGeneratingOrientationNotifications` was not declared; use
  `NSSelectorFromString` + `objc_msgSend` (include `<objc/message.h>`) or an
  `NSInvocation`. `performSelector:` with a runtime selector triggers
  `-Warc-performSelector-leaks` under `-Werror`.
- `-Werror` makes unused static functions/globals fail; after removing GUI
  decorations, remove the now-unused helpers (rainbow/glitch/progress) rather
  than leaving them.
- `contactTestBitMask`, not `contactBitMask`, is the SpriteKit property.
- `gh release download` outside a git clone needs `-R/--repo`.
- The workflow is `workflow_dispatch`-only; a push will not build. Push, then
  run the workflow explicitly, and verify the release asset hash.

## 3. Static analysis and dump evidence

### 3.1 Method

The IPA was obtained through the authenticated GitHub API (`gh`), not an
anonymous raw URL (the repo is private). The Mach-O is already decrypted
(`cryptid 0`), so no decryption step was needed. Tools used:
`llvm-nm`, `llvm-objdump -d`, `otool`/Mach-O section/property mapping, and
Swift symbol/offset tables. The offsets below were read from the binary's
property-offset tables and confirmed by accessor code; the exact mask values
were confirmed in the constructors/`didBegin`/`gameOver` disassembly. The
legacy 1.2 analysis uses the matching decompilation and host tests. There is
no local iOS device/SDK in this Linux environment; runtime values were not
sampled with Frida/device logs.

### 3.2 Symbols, offsets, and property tables

| Symbol / fact | Address / value | What it shows |
| --- | --- | --- |
| `ResultBoard.setBestScore:` | 0x100012f88 | Builds key `"bestScore"`, `setInteger:forKey:` on `standardUserDefaults`, then `synchronize`. |
| `GameScene.handleScore` | 0x1000b380 | Loads score offset from table 0x10005f5b8 (= 8), increments Int64 at `self+8`, 1000 bonus, updates `scoreLabelNode`/`scoreLabelNodeInside`, haptics/sounds. |
| `GameScene.makePipe` | 0x1000e768 | `SKSpriteNode`, scale 2, static body, category 4, contact 1; no collision setter (default full). |
| `GameScene.spawnPipe` | 0x1000a2cc | Creates container at 0x10005d000+0x1e0, adds two `makePipe` + one `makeScoreNode`, builds a `moveByX:y:duration:` sequence and runs it on that container; the pipes node (metadata 0x668) is the parent. |
| `GameScene.makeScoreNode` | 0x1000a59c | `SKNode` (not `SKSpriteNode`), static body, category 8, collision 0, contact 1; 4×4 rectangle; score sensor. |
| `GameScene.didBegin` | 0x1000d46c | Reads +0x5e0 guard; reads +0x5e8 over/dead state; ORs bodyA/bodyB categories; bit 8 → `handleScore`; bit 4 with +0x5e8 clear → `gameOver`; bit 1 → `handleGroundCollision`. |
| `GameScene.gameOver` | 0x1000a6b4 | Early-returns if +0x5e8 is set; otherwise sets +0x5e8=1, +0x5d8=1, +0x5f0=0, freezes, builds result/overlay, resets bird/ground physics, animation. |
| `GameScene.bird` getter | 0x1000052f8 | Reads bird offset from table 0x10005f6c8 (= 224 = 0xe0); lazily creates via `makeBird`. |
| `GameScene.score` getter | 0x100004fc8 | Reads the Int64 at `self+8`. |
| `makeBird` | 0x100006d70 | Dynamic body, category 1, collision/contact 6 (ground bit 2 + pipe bit 4), circle radius 1.5. |
| `makeGround` | 0x100006e68 | Static body, category 2. |
| `resetScene` | 0x100009244 | Removes result/flappyBird, re-adds score labels, score 0, bird speed 1, bird physics dynamic false/velocity 0/collision 6, clears 0x5e8/0x5d8/0x5f0, sets 0x5d0=1, idle animation. |
| `update` | 0x100007470 | Reads the +0x5e0 flag and calls `updateBirdRotation` only; bird velocity is not overwritten per frame. |
| `createGroundMovement` / `updateSky` | 0x100005e9c / 0x10000611c | Ground/sky `moveBy` actions; confirms pipes are not moved by those actions. |

Measured `GameScene` offsets used by the tweak:

```
score          Int64        +0x08   (handleScore increments this)
pipes          SKNode*      +0x0d8  (parent of pipe-pair containers)
bird           SKSpriteNode* +0x0e0 (dynamic, category 1)
game-over bool Bool         +0x21 (33)
showing bool   Bool         +0x23 (35)
waiting bool   Bool         +0x24 (36)
scene guard bool Bool       +0x5e0
didBegin guard Bool         +0x5e8
misc bools     Bool         +0x5d8, +0x5f0, ...
```

Property-offset tables: `0x10005f5b8` = 8 (score), `0x10005f6c0` = 216
(0xd8, pipes), `0x10005f6c8` = 224 (0xe0, bird).

### 3.3 Runtime flow and the God Mode mask math

`GameScene.didBegin` is the gate for every collision:

1. It reads a bool at `self+0x5e0`; if set, it returns immediately.
2. It reads the bool at `self+0x5e8` (already dead/over). When set, it checks
   the bird speed (1.0 or 2.0) and takes the dead/falling path.
3. It reads `bodyA`/`bodyB` category bits:
   - bit 0 (1): bird
   - bit 1 (2): ground
   - bit 2 (4): pipe body
   - bit 3 (8): score trigger
4. If the OR has bit 3 (trigger), it calls `handleScore`.
5. If the OR has bit 2 (pipe) and `self+0x5e8` is clear, it calls `gameOver`.
6. If the OR has bit 1 (ground), it calls `handleGroundCollision`.

`gameOver` early-returns if +0x5e8 is already set. Otherwise it sets
+0x5e8=1, +0x5d8=1, +0x5f0=0, freezes, builds the result/overlay, and resets
the bird/ground physics (dynamic false/collision 2, then dynamic true/
collision 1, then animation). The pipe contact is what calls `gameOver`, not
mere overlap.

The bird's dumped masks are collision/contact 6 (bits 1+2), not including the
trigger bit 8. The trigger's own contact is 1 and its collision is 0. A
correct God Mode must:

- set the bird's collision/contact to `0x9` (bit 0 bird + bit 3 trigger),
  so pipe/ground contacts do not reach `didBegin`;
- clear obstacle collision/contact (pipes/ground/other) so a stale mask cannot
  reintroduce the death contact;
- leave category-8 triggers untouched so their contact 1 still scores;
- re-apply every 0.1 s so pipes spawned later are covered, and prune stale
  entries.

The old `collisionWas & 0x9` with the dumped bird collision 6 is
`6 & 9 = 0`; that would have cleared all bird contacts and broken scoring.
The current code uses the literal `0x9` for both bird masks, not a masked
old value. No Pipes is the narrower version: hide/clear category-4 pipes
(collision **and** contact), keep the bird/triggers; the bird's contact 6
could otherwise pair with a pipe whose collision was cleared but contact
left set.

### 3.4 Dump evidence for the other cheats

| Function / address | What the dump shows | Consequence for the tweak |
| --- | --- | --- |
| `makeBird` 0x100006d70 | dynamic body, category 1, collision/contact 6, circle radius 1.5. | Bird masks do not include trigger bit 8; God Mode must set 0x9 and clear obstacles, not rely on 6. |
| `makeGround` 0x100006e68 | static body, category 2. | Ground is an obstacle; God/No Pipes must clear/avoid it; it is not a pipe. |
| `makePipe` 0x10000e768 | static body, category 4, contact 1, rectangle; no collision setter (default full). | Pipe halves are static category-4 bodies; No Pipes hides them and clears both masks; God Mode clears them. |
| `makeScoreNode` 0x10000a59c | static body, category 8, contact 1, collision 0, 4×4 rectangle. | Score is a sensor; keep its contact 1; never clear it or scoring breaks. |
| `handleScore` 0x10000b380 | loads `self+8`, adds 1, compares 1000 for the bonus, updates both labels, haptics/animations. | Confirms Int64 score offset 8 and two labels; writing the Int64 and INF is sufficient; the game keeps incrementing. |
| `resetScene` 0x100009244 | removes result/flappyBird, re-adds score labels, score 0, bird speed 1, bird physics dynamic false/velocity 0/collision 6, clears 0x5e8/0x5d8/0x5f0, sets 0x5d0=1, idle animation. | A round reset can replace/reset the score label and bird masks; Infinite Score must re-acquire/re-base; God/No Pipes must reapply masks; reset all must restore. |
| `spawnPipe` 0x10000a2cc | creates container at 0x10005d000+0x1e0, adds two `makePipe` + one `makeScoreNode`, builds a `moveByX:y:duration:` sequence and runs it on that container; pipes node is the parent. | Pipes move by per-container actions, not the parent. Speed must change `container.action.speed`; subtracting from the parent position does not scale the per-container travel (the old implementation was wrong). |
| `update` 0x100007470 | reads the +0x5e0 flag and calls `updateBirdRotation` only. | Bird velocity is not overwritten by the per-frame update, so Fly/Auto-flap velocity writes persist; physics moves the bird. |
| `createGroundMovement` 0x100005e9c / `updateSky` 0x10000611c | ground/sky `moveBy` actions. | Confirms the pipes are not moved by ground/sky actions; the per-container `spawnPipe` action is the speed target. |

The first God Mode pass used `collisionWas & 0x9`; with the dumped bird
collision 6 that evaluates to 0, which would drop all bird contacts. The
code now sets the bird collision/contact to 0x9 and clears obstacle
collision/contact. No Pipes now clears the pipe contact too, because
collision 0 alone could still pair with the bird's contact 6. These are
dump-derived fixes, not guesses.

### 3.5 What the dump does not prove

- It does not prove runtime offsets on a different app build; Swift layout
  can change. Re-run the analysis or use Swift runtime metadata for a new
  IPA/version.
- It does not prove the tweak survives every runtime path (new pipes, reset,
  background/foreground, orientation, toggle combinations, kill/relaunch).
  Those need device tests/logs; the 0.1 s/0.5 s timers are mitigation, not a
  hook into the game's update loop.
- It does not prove a label-only or mask-only change is the full effect.
  Infinite Score writes the real Int64 score and pins the label; High Score
  writes the defaults/file the result board reads; God/No Pipes change masks
  on live nodes; Speed changes the action speed; Fly/Auto-flap write
  velocity; Freeze pauses the scene. The legacy label-only limitation no
  longer applies to the arm64 Infinite Score implementation.
- It does not prove the GUI is visually correct; the dock/responsive/compact
  changes are compile-verified, not device-visualized.

## 4. Current cheat implementation matrix

“Dump-derived” means the mechanism is based on the disassembly/offset evidence
in §3; “CI-verified” means the arm64 build passed; “device-unverified” means
no device/emulator was available here. The actual runtime status is shown in
the panel footer and logged; the toggle should not be considered active only
because the switch is on.

| Toggle | Dump-derived real mechanism | Restore / edge cases | Verification |
| --- | --- | --- | --- |
| No Pipes | Hides category-4 pipe halves and clears both `collisionBitMask` and `contactTestBitMask`; bird and category-8 triggers stay active, so scoring continues through trigger contact 1. Re-applies every 0.1 s; prunes stale nodes. | Restores each node's original `hidden`, collision, and contact captured at discovery; new nodes tracked. If no pipes/container are found, status says “hook required”/“no pipe nodes found” rather than claiming success. | Dump-derived + CI; device-unverified. |
| God Mode | Sets the bird's collision/contact to `0x9` (bird bit 1 + trigger bit 8), clears obstacle collision/contact, leaves category-8 triggers untouched; re-applies every 0.1 s. Blocks the pipe/ground contact that calls `gameOver` while the trigger scores. | Restores the bird's and obstacles' original masks/hidden states. Old `collisionWas & 0x9` bug fixed; do not reintroduce it. If the bird is inside a pipe body, pipes may need reseeding ahead of the bird on toggle; the current implementation focuses on masks/sync. | Dump-derived + CI; device-unverified; the 0x9 math is the key check. |
| Infinite Score | Writes the real Int64 score at `GameScene+0x08` to 2,000,000,000 every 0.1 s and sets the score label to `INF`; `handleScore` keeps incrementing, so the result board/high score see 2B. Re-acquires the score label if `resetScene` recreates it and re-bases the saved score/label for the new round. | Restores the captured score and label text; no stale INF/old score on restore. If the backend/label is not found, status reports that instead of pretending. | Dump-derived + CI; device-unverified (especially across round reset). |
| High Score | Writes `INT32_MAX` to `NSUserDefaults` key `"bestScore"` (the key `ResultBoard.setBestScore:` uses); keeps a legacy `score.dat` snapshot for compatibility. | Restores both defaults and file; if the file/defaults are read-only or missing, status reports the failure and the in-memory original remains. | Dump-derived + CI; device-unverified (save format/key target). |
| Fly | Every 0.1 s sets the bird's `physicsBody.velocity` to `(0, 320)` using the bird at `GameScene+0x0e0`; `update` only calls `updateBirdRotation`, so the write persists. | Stops writing; physics takes over. If the bird is not found, status says “bird not found”. | Dump-derived + CI; device-unverified. |
| Speed | Sets every live pipe container's `action.speed` to 2.0. The dump shows the per-container moveBy sequence from `spawnPipe`; the parent `pipes` node is not the motion owner. New containers are picked up by the 0.1 s tick. The implementation looks up the action via KVC (`actions`/`action`) and checks `SKAction` because this SDK/build did not expose the property; it sets the speed on the live action. | Restores each container's action speed to 1.0 and clears the applied flag on off/reset; if the pipes container is not found, status says “pipes container not found”. | Dump-derived + CI; device-unverified. |
| Big Gap | Discovers pipe-pair containers under `pipes`; each pair has two category-4 sprites. Captures local positions, shifts upper +26 / lower −26 relative to the base, appends new pairs, preserves existing bases. Validates pair pointers against the current pipes container and restores base positions. | Restores base positions and clears the pair list; if a pair/pointer is dangling, it is skipped/pruned rather than written. Assumes two category-4 sprites per pair (not device-verified). | Dump-derived + CI; device-unverified; pair-count assumption is a risk. |
| Auto-flap | Every 0.3 s (the 3rd 0.1 s tick) sets the bird's velocity to `(0, 220)`. | Stops writing; physics takes over. If the bird is not found, status says “bird not found”. | Dump-derived + CI; device-unverified. |
| Freeze | Sets `SKScene.isPaused = YES`; restores the previous value on off. | Restores `isPaused`; if the scene is nil/not found, status reports it. Pausing may also stop the spawner/physics; that is the intended freeze but is device-unverified. | Simple property change + CI; device-unverified. |

**Real vs display-only:** all nine act on the real 4.5 runtime — node
visibility/masks, the actual Int64 score, `NSUserDefaults`, physics velocity,
each pipe container's action speed, and the scene pause flag. The legacy
`Cheats.c` 1.2 core also has real engine cheats but is not wired into the
arm64 build. Fly/Auto-flap/Big Gap use 0.1 s/0.3 s writes and are not
device-tested here; Speed acts on the per-container action speed, not a
position write. The score label is re-acquired when `resetScene` recreates
it, and the infinite score writes only after the score label matches the
score slot. If the backend is not ready, the status says “hook required”
instead of pretending a toggle worked.

**Shared-mechanic audit:** God Mode/No Pipes share node mask bookkeeping and
the 0.1 s re-apply; Speed shares the pipe-container/action lookup; Infinite
Score shares the score-label acquisition/rebase; Big Gap shares the pipes
container/pair discovery; all share the prune/sync and reset paths. Changing
one can affect the others; re-run the matrix after any shared change.

## 5. Current implementation map

- `FlappyBirdIOS.mm` is the arm64 tweak. It tracks `SKNode`s in
  `SkNodeState` (including `isTrigger`, `isBird`, `contactWas`, and the node
  pointer), with `MAX_SK_NODES` 256. The 0.5 s discovery sync finds new
  physics bodies/pipe bodies; the 0.1 s advanced tick re-applies God/No Pipes,
  writes Fly/Auto-flap/Big Gap/score, and re-applies Speed action speeds.
  `pruneSkNodes` drops dangling entries before writes; `logSceneDiag` logs
  bird/pipes/pipe children/triggers/bird mask/score/label; per-cheat warn
  statuses (“fly · bird not found”, “speed · pipes container not found”,
  “auto-flap · bird not found”, “gap · pipes container not found”) make a
  missing target visible instead of silent.
- `ensureScoreLabel`/`labelInScene`/`syncScoreLabel` find/re-acquire the
  topmost numeric score label above mid-screen; `resetScene` can replace it,
  so the tweak drops the stale pointer/label and re-bases the saved score for
  the new round. The infinite-score write is gated on the label matching the
  score slot, and restore does not resurrect an old score.
- `setPipesActionSpeed` walks `pipes.children`, checks for a category-4 child,
  looks up the container action via KVC (`actions`/`action`), and sets its
  `speed` (2.0 on, 1.0 off/reset); `g_speedWasApplied` tracks the restore.
- `applySkNode` implements the dump-derived mask policy: God Mode bird
  `0x9` on both collision/contact, obstacles `0` on both, triggers untouched;
  No Pipes hides/clears category-4 pipes on both masks and restores captured
  `hidden`/collision/contact. The God/No Pipes policy is re-run every 0.1 s
  and after new nodes are discovered.
- `applyEnabledSkCheats` re-applies saved toggles when the `SKView` appears;
  `resetAll` restores every captured value and the scene/score/action state.
  Toggles persist under `fbios.*` keys; statuses include “hook required” when
  the backend/target is not ready.
- GUI: the panel is a dark cyber glass card with a single cyan accent, 18 pt
  corners, safe-area aware, 260–420 pt width, up to 620 pt height clamped to
  the screen, compact mode under ~520 pt available height (smaller header/
  footer/rows, sub-descriptions drop out), and a resize grip hidden in compact
  mode. The minimized state is a 164×40 docked bottom pill (bird glyph, `XERX`,
  `»`) above the home indicator, with **no floating circular button** and no
  pulse. The header has `XERX`, a bird mark, an active-count pill, and a
  minimize button; nine 48 pt rows (icon, name, optional one-line explanation,
  state dot, 60 pt switch), active cyan tint/border, footer Reset all and a
  monospaced status line. Open/close uses a damped spring (instant under Reduce
  Motion) with a light haptic; orientation/active observers relayout the panel
  and dock.
- Build/source notes: `FlappyBirdIOS.mm` is Objective-C++ (`.mm`), ARC, and
  uses KVC for the SDK-hidden `SKNode.action`/`actions`, `objc_msgSend`/
  `<objc/message.h>` for the orientation init, `[UIFont fontWithName:@"Menlo"
  size:]` for monospaced text, and `contactTestBitMask` (not
  `contactBitMask`). The build was fixed by removing unused static GUI helpers
  to satisfy `-Werror`; do not re-add dead helpers without marking/using them.
- Legacy `Cheats.c` remains separate and host-tested; it is not called by the
  arm64 path. Do not mix the 1.2 `game_frame` offsets into the 4.5 tweak.

## 6. Verification, limits, and stability risks

### 6.1 What is verified

- Static/dump evidence: the function/mask/offset/reset/spawn/update facts in
  §3 were read from the arm64 binary (`cryptid 0`, IPA sha256 above).
- CI: run `52130809870` is green for source commit `9f553ad`; it compiled
  `FlappyBirdIOS.mm`, linked/stripped/signed, collected `dist/*.dylib`,
  uploaded the artifact, and published/updated `fbios-latest`. The release
  asset hash matches the run artifact.
- Legacy host tests pass with a 32-bit compiler (`clang -m32`/armv7 target);
  the 64-bit build intentionally stubs the legacy core.
- The build log confirms the arm64 tweak compiles on `macos-15` with Theos;
  that is the real compile check for this environment.

### 6.2 What is not verified

- No iOS device/emulator/SDK in this Linux environment. Runtime behavior,
  masks/offsets at runtime, the dock/visual layout, and crash freedom are not
  device-verified. The user's crash was not reproduced.
- Runtime offsets/categories for this exact 4.5 build were not sampled on a
  device; they come from the binary/property tables and accessor/disassembly
  evidence. An app update can change Swift layout.
- Speed's per-container action speed, Freeze's `scene.paused` side effects
  (spawner/physics), Big Gap's two-category-4-per-pair assumption, and the
  score-label re-acquisition across resets need device confirmation.
- The GUI/dock/minimized/responsive/compact changes are compile-verified but
  not visually device-tested; safe-area/orientation behavior needs a device
  check.
- The legacy 1.2 path is host-tested only; the `game_frame` hook is not
  installed/verified for the 4.5 IPA and must not be used with 1.2 offsets on
  the 4.5 target.

### 6.3 Stability risks and mitigations

| Risk | Why it matters | Current mitigation | Next check |
| --- | --- | --- | --- |
| Runtime offsets/categories change in an app update | Wrong writes/crashes or “hook required” | Status warns; offsets are documented; analysis is build-specific. | Re-dump the new IPA/version before shipping; do not reuse old offsets blindly. |
| Pipes/triggers spawn after a toggle | New nodes keep the old masks/hidden state | 0.1 s re-apply + 0.5 s discovery + `pruneSkNodes`; No Pipes/God re-run the policy. | Toggle on during a round, let several pipes spawn, then score/play; check new pipes. |
| Speed's action is recreated/changed faster than 0.1 s | The tweak may restore/apply to a stale action | It looks up the live container action every tick and sets speed; reset/off restores. | Speed on/off across many pipes/new containers; if still wrong, hook the spawner/action owner. |
| `resetScene` replaces the score label/reset bird | Infinite Score could pin a stale label or restore an old score | Re-acquire the label, re-base the saved score/label, gate the write on the label/score slot, restore contact masks too. | Play, die, restart repeatedly with Infinite Score on/off; check INF follows the new round and disable restores. |
| Big Gap assumes two category-4 sprites per container | A different pair layout could shift the wrong nodes/restore incorrectly | Validates pair pointers against the current pipes container; skips dangling; restores base positions. | Inspect live pair counts; if not two, adjust the discovery/assumption and re-test. |
| Freeze pauses more than intended (spawner/physics) | The game may appear frozen/hard to resume | It stores/restores `scene.paused`; status reports nil/target issues. | Test freeze on/off, background/foreground, resume; if unacceptable, use a narrower pause/hook. |
| Shared mask policy between God/No Pipes | One toggle can overwrite the other's masks | The policy is re-derived/re-applied every 0.1 s; No Pipes hides/clears pipes, God sets bird 0x9/obstacles 0/triggers untouched; restore only the disabled toggle's captured values per the active set. | Test God+No Pipes combinations, toggle one off, then the other; verify scoring/no death and restore. |
| Per-frame structural mutation or timer storms | Crash/force-close | No physics-body removal/replacement; hides/masks/properties; prune; limited sync; restore on off/reset. | Stress toggle on/off rapidly, kill/relaunch, check memory/crash logs. |
| GUI/dock/minimized layout | Floating icon, safe-area/orientation issues, unreadable compact panel | Docked pill (no floating circle), safe-area/compact, observers, build fixes. | Device visual test in portrait/landscape, notched/home-indicator, open/minimized/rotation/background. |

### 6.4 What to send if something is wrong

Send the exact app/iOS version, the toggle sequence and timing, whether the
panel says “hook required”/a “not found” status, any crash log/device log,
and the tweak's `fbios diag ...` output if available (bird/pipes/pipe
children/triggers, bird mask, score, score label). Include whether the issue
reproduces after kill/relaunch and after toggling one cheat at a time. That
lets the next step compare live masks/offsets to the dump instead of guessing.

## 7. Handoff checklist for another AI

1. **Pin the target:** bundle id/version/build/IPA sha256/arch/cryptid; confirm
   it is the 4.5 arm64 Swift/SpriteKit build, not 1.2. Record the exact commit
   and build/run/release if changing source.
2. **Read the context:** this report, `ANALYSIS_SWIFT_45.md`, `README.md`,
   `DESIGN.md`, `CHEATS_RESEARCH.md`, and the project skill. Check
   `git status`/`git log`; do not overwrite the user's work.
3. **Dump before changing:** for any new/changed cheat, identify owner/selector/
   node/property, offset/accessor, reset/recreate path, motion/action owner,
   categories/masks on every side, and the shared mechanics. Compute the mask
   math before writing it; check for `&` tests that evaluate 0. Confirm with
   disassembly/property tables and, if possible, a one-line runtime log.
4. **Design the change:** prefer the least invasive property/mask/action
   change; snapshot/restore exact values; handle new nodes and reset/recreate;
   audit every toggle sharing the mechanic; avoid per-frame structural
   mutation; add a visible status/log for missing targets; update docs/skill.
5. **Build/CI:** local `make clean && make` if macOS/Theos is available;
   otherwise `gh workflow run build.yml --ref main` (workflow is
   `workflow_dispatch`-only; a push will not build), watch the run, read
   failures with `gh run view <id> --log-failed`, fix/push/rerun. Use the
   build-pitfalls list in §2.4. Verify the release asset hash if a new dylib is
   published; docs-only changes do not need a dylib rebuild.
6. **Test:** host legacy tests if touching `Cheats.c`; on device, test each
   toggle on/off, play/reset, new pipes, reset/recreate, toggle combinations,
   kill/relaunch, orientation/background, and the minimized/dock state. Send
   logs/status/sequence for failures. Do not claim device-tested from a green
   build.
7. **Update docs/skill:** revise this report, `ANALYSIS_SWIFT_45.md`,
   `README.md`, and `skills/flappybird-tweak/SKILL.md` (and its reference
   report) to match the code; commit/push; if source changed, rebuild and
   update the release/run/asset facts. Keep the security/scope note verbatim
   and the “not DRM/payment bypass / no other apps” boundary.
8. **Red flags / do-nots:** no assumptions from another version; no unverified
   hook addresses; no per-frame structural mutation; no redistribution of the
   target/IPA/assets; no detection defeats for software the user does not
   control; no claiming a green build is runtime proof; no secrets/tokens in
   the repo; no modifying the user's app/build without authorization.

Useful commands:

```sh
cd /home/user/linux/flappybird-ios
git status --short
git log --oneline -10
gh run list --workflow build.yml --limit 5 --json databaseId,status,conclusion,headSha,createdAt,url
gh workflow run build.yml --ref main
gh run watch <run-id> --exit-status
gh run view <id> --log-failed
gh release view fbios-latest -R xerruyz-bot/flappybird-ios --json tagName,assets
gh release download fbios-latest -R xerruyz-bot/flappybird-ios --pattern '*.dylib' --dir /tmp/fbio_latest
sha256sum /tmp/fbio_latest/*.dylib
gcc-13 -m32 -std=c11 -Wall -Wextra -O2 -I. Cheats.c tests/test_cheats.c -o /tmp/test_cheats && /tmp/test_cheats
```

For binary work: `llvm-nm`, `llvm-objdump -d`, `otool`, `strings`, Ghidra/
rizin/radare2 as appropriate; recover offsets from the target's accessor/
property tables, not from another version. If a selector/property is not
declared in the SDK, use KVC/`NSSelectorFromString`/`objc_msgSend` (with
`<objc/message.h>`) or `NSInvocation`, and beware `-Werror`/ARC warnings.

## 8. Changelog / current state

- `9f553ad` — “Remove unused GUI helpers to satisfy -Werror” (last code
  commit; build run `52130809870` green; release asset hash above).
- `b598890` — “Build fix: import objc/message.h for orientation init”.
- `d0ad9cd` — “Build fix: KVC action lookup and objc_msgSend orientation init”.
- `1389bf8` — “Fix build errors: contactTestBitMask, action array, __block,
  Menlo fonts, orientation selector”.
- `3940060` — “Dump-first fixes: God Mode masks, Speed action speed, score
  label reacquire, dock/responsive panel”.
- Earlier: `7e2e615`, `838d783`, `69e8b1b`, `f21f08c` (build/ARC/compile
  fixes and the 9-cheat refactor); CI runs `52126791940` (green), then the
  failed/then-green sequence above; release `fbios-latest`.
- This report + `skills/flappybird-tweak/SKILL.md` + its reference report +
  README links are docs-only on top of `9f553ad`; they do not change the
  dylib. The current update also updates `scripts/push_and_build.py`
  (`--repo`, `--no-commit`, `--commit-message`) and documents the
  workflow_dispatch push method. The last verified build/release remains valid
  for source `9f553ad`; if source changes, rebuild and update the run/asset
  facts.

## 9. References

- `ANALYSIS_SWIFT_45.md` — full 4.5 symbol/offset/cheat analysis.
- `README.md` — user-facing behavior/build/limits.
- `DESIGN.md` — UI/force-close/legacy research.
- `CHEATS_RESEARCH.md` — 1.2 research/current arm64 behavior/sources.
- `skills/flappybird-tweak/SKILL.md` — agent-facing workflow (also copied to
  the Hermes profile as `flappybird-tweak`).
- `skills/flappybird-tweak/references/complex-report.md` — copy of this report
  for the skill.
- Generic skill: `ios-tweak-reverse-engineering` (includes the dump-first
  §2d workflow, hook rules, verification/limits, and failure patterns).
