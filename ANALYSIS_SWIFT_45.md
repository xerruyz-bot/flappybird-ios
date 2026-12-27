# Flappy Bird 4.5 (arm64 Swift/SpriteKit) — cheat surface analysis

Target: `org.brandonplank.flappybird` 4.5, IPA
`org.brandonplank.flappybird.ipa` from `xerruyz-bot/flappybird-ios`.
IPA sha256: `76877101e96ffbcb2c1f39cce8c665de3645d0bf112834cb3956b49244463a32`.

> Handoff: see [COMPLEX_REPORT.md](COMPLEX_REPORT.md) for the full build/CI,
> verification-limit, stability-risk, and another-AI checklist, and
> [skills/flappybird-tweak/SKILL.md](skills/flappybird-tweak/SKILL.md) for the
> agent workflow (a copy of the report is in
> `skills/flappybird-tweak/references/complex-report.md`).

## 1. What the IPA is

* Mach-O arm64 executable, 895,488 bytes, `LC_ENCRYPTION_INFO_64` with
  `cryptid 0` — already decrypted/unencrypted.
* `Info.plist`: `CFBundleShortVersionString` 4.5, `CFBundleVersion` 1,
  `MinimumOSVersion` 16.0, `UIDeviceFamily` [1,2], bundle id
  `org.brandonplank.flappybird`.
* Not the 2013 1.2 game. It is a modern Swift/SpriteKit rebuild with
  `GameScene.sks`, `Actions.sks`, `Assets.car`, fonts and sounds.
* Swift metadata is present (the binary has Swift symbols/prototypes), so the
  game logic is Swift, not the old OpenGL ES 2 `Game` struct.

## 2. Symbols and offsets recovered by disassembly

Tooling: `llvm-nm`, `llvm-objdump -d`, and a small Mach-O section mapper.
The offsets below were read out of the binary's property-offset tables and
confirmed by the accessor code.

| Symbol | Address | What it does |
| --- | --- | --- |
| `ResultBoard.setBestScore:` | 0x100012f88 | Builds the key `"bestScore"`, calls `setInteger:forKey:` on `standardUserDefaults`, then `synchronize`. |
| `GameScene.handleScore` | 0x1000b380 | Loads the score offset from table `0x10005f5b8` (= 8), increments the Int64 at `self+8`, updates the score label, calls `enableSuper` at 1000, plays hit/flap sounds and haptics. |
| `GameScene.makePipe` | 0x1000e768 | Creates an `SKSpriteNode`, scale 2, static physics body, `categoryBitMask = 4`, contact mask 1. |
| `GameScene.spawnPipe` | 0x1000a2cc | Creates a container, adds two pipe sprites plus a `makeScoreNode` trigger, adds the container to the `pipes` node at `self+0xd8` (table `0x10005f6c0` = 216). |
| `GameScene.makeScoreNode` | 0x1000a59c | Creates an `SKNode` (not an SKSpriteNode) with a static body, category 8, collision 0, contact 1; this is the score trigger. |
| `GameScene.didBegin` | 0x1000d46c | Pipe contact (category 4) → `gameOver`; score-trigger contact (category 8) → `handleScore`. |
| `GameScene.gameOver` | 0x1000a6b4 | Sets bools at +0x21 (33) and +0x23 (35), clears +0x24 (36), shows the result board, plays haptics/fade. |
| `GameScene.bird` getter | 0x1000052f8 | Loads the bird offset from table `0x10005f6c8` (= 224 = 0xe0), lazily creates it via `makeBird` if nil. |
| `GameScene.score` getter | 0x100004fc8 | Reads the same Int64 at `self+8`. |

Measured `GameScene` offsets used by the tweak:

```
score          Int64        +0x08   (handleScore increments this)
pipes          SKNode*      +0x0d8  (container of pipe-pair containers)
bird           SKSpriteNode* +0x0e0 (dynamic, category 1)
game-over bool Bool         +0x21 (33)
showing bool   Bool         +0x23 (35)
waiting bool   Bool         +0x24 (36)
```

Pipe categories: pipe bodies = 4 (static), score triggers = 8 (static,
collision 0, contact 1). The bird is dynamic, category 1. The ground is a
separate physics body.

## 3. Cheat → implementation mapping

| Cheat | Real mechanism | Restore |
| --- | --- | --- |
| No Pipes | Hide pipe halves (category 4) and clear both their `collisionBitMask` and `contactBitMask`. The bird and score triggers (category 8) stay active, so scoring continues through the triggers' contact 1. New pipes are hidden/re-applied every 0.1 s. | Restore each node's `hidden` and both masks captured at discovery. |
| God Mode | Set the bird's `collisionBitMask`/`contactBitMask` to `0x9` (bird bit 1 + trigger bit 8) and clear both masks on obstacle bodies (pipes/ground/other); leave the category-8 triggers untouched. This prevents the category-4/2 contact that calls `gameOver` while the trigger's own contact 1 still scores. Re-applied every 0.1 s. | Restore the bird's and obstacles' original masks/hidden states. |
| Infinite Score | Write `2,000,000,000` to the Int64 score at `self+8` every 0.1 s and set the score label to `INF`. The game's `handleScore` keeps incrementing; re-pinning stops overflow and keeps the result board/high score at 2B. | Restore the captured score and label text. |
| High Score | Write `INT32_MAX` to `NSUserDefaults` key `"bestScore"` (the key `ResultBoard.setBestScore:` uses); legacy `score.dat` snapshot kept for compatibility. | Restore both. |
| Fly | Every 0.1 s set the bird's `physicsBody.velocity` to `(0, 320)` using the bird at `self+0xe0`. | Stop writing; the physics body takes over again. |
| Speed | Set every live pipe container's `action.speed` to 2.0. The 4.5 `spawnPipe` runs a moveBy sequence on each container (the node owning the two category-4 sprites + score trigger), so this doubles the actual scroll; new containers are picked up by the 0.1 s tick. | Restore each container's action speed to 1.0 (and clear the applied flag). |
| Big Gap | Discover pipe-pair containers under `pipes`; each pair has two category-4 sprites. Capture their local positions, then shift the upper +26 and lower −26 relative to the base. New pairs are appended; existing bases are preserved. | Restore base positions and clear the pair list. |
| Auto-flap | Every 0.3 s (3rd 0.1 s tick) set the bird's velocity to `(0, 220)`. | Stop writing. |
| Freeze | Set `SKScene.isPaused = YES`; restore the previous value on off. | Restore `isPaused`. |

UI: nine rows, a responsive dark/cyber panel (safe-area aware, compact mode on
short windows, sub-descriptions dropped when rows get short), and a docked
bottom pill when minimized instead of a floating circular button. Toggles
persist under `fbios.*`; a 0.1 s advanced tick and a 0.5 s discovery sync add
new physics nodes. Speed acts on the per-pipe-container action speed (the
spawner's moveBy sequence), not the parent pipes node. The cache prunes
removed/deallocated nodes, Big Gap pair pointers are validated against the
current pipes container, and Infinite Score re-acquires the score label when
`resetScene` recreates it and re-bases the saved score/label for the new round.
It never replaces physics bodies or rewrites assets.

### 2.1 Runtime flow: why God Mode must block the contact

`GameScene.didBegin` (0x1000d46c) is the gate for every collision:

1. It reads a bool at `self+0x5e0`; if set, it returns immediately.
2. It reads the bool at `self+0x5e8` (the "already dead/over" state). When set,
   it checks the bird speed (1.0 or 2.0) and takes the dead/falling path.
3. It reads `bodyA`/`bodyB` category bits. The bits used here are:
   - bit 0 (1): bird
   - bit 1 (2): ground
   - bit 2 (4): pipe body
   - bit 3 (8): score trigger
4. If the OR has bit 3 (trigger), it calls `handleScore` (0x1000b380).
5. If the OR has bit 2 (pipe) and `self+0x5e8` is clear, it calls `gameOver`
   (0x1000a6b4).
6. If the OR has bit 1 (ground), it calls `handleGroundCollision`
   (0x1000b7ac).

`gameOver` first reads `self+0x5e8`; if it is already set it jumps to the
"+0x630" early/already-over path. Otherwise it sets `0x5e8=1`, `0x5d8=1`,
`0x5f0=0`, freezes the world, builds the result/overlay, and resets the bird
and ground physics (dynamic false/collision 2, then dynamic true/collision 1,
then `applyBirdAnimation`). That is the actual death flow: the pipe contact is
what calls `gameOver`, not the sprite simply overlapping.

So a correct God Mode is a collision/contact-mask fix at the contact source:
keep the bird/trigger bits and remove the bird's pipe/ground contact. The dump
shows the bird is dynamic category 1 with collision/contact 6 (ground bit 2 +
pipe bit 4), while the score trigger is static category 8 with collision 0 and
contact 1. Setting the bird's masks to `0x9` (1|8) means category 4/2 contacts
never reach `didBegin`, while category 8 triggers still score through their own
contact 1; the obstacles are also cleared so a stale mask cannot reintroduce
the death contact. Clearing every node's mask (the earlier approach) also
removed the bird/trigger contact and could break scoring, and it did not cover
pipes spawned between syncs. The current implementation does both: the bird
masks are `0x9`, obstacles have collision/contact 0, triggers are untouched,
and the whole set is re-applied every 0.1 s. No Pipes is the narrower version:
hide/clear category-4 pipes (both masks), keep the bird/triggers.

### 2.2 Dump evidence for the other cheats (not assumptions)

| Function / address | What the dump shows | Consequence for the tweak |
| --- | --- | --- |
| `makeBird` 0x100006d70 | dynamic body, category 1, `collisionBitMask` 6 and `contactTestBitMask` 6 (ground bit 2 + pipe bit 4), circle radius 1.5. | The bird's own masks do not include the trigger bit 8; the score sensor is the trigger's contact 1. God Mode must set the bird masks to 0x9 and clear obstacles, not rely on the original 6. |
| `makeGround` 0x100006e68 | static body (`setDynamic:0`), category 2. | Ground is an obstacle; God Mode/No Pipes must clear/avoid it, and it is not a pipe. |
| `makePipe` 0x10000e768 | static body (`setDynamic:0`), category 4, contact 1, rectangle body; no collision setter (default full). | Pipe halves are static category-4 bodies. No Pipes hides them and clears both masks; God Mode clears them. |
| `makeScoreNode` 0x10000a59c | static body, category 8, contact 1, collision 0, 4x4 rectangle. | The score is a sensor, not a physical collider. Keeping its contact 1 and never clearing it is what preserves scoring. |
| `handleScore` 0x10000b380 | loads `self+8`, adds 1, compares 1000 for the bonus, updates `scoreLabelNode`/`scoreLabelNodeInside`, plays haptics/animations. | Confirms the Int64 score offset 8 and the two score labels; writing the Int64 and INF is sufficient, and the game keeps incrementing. |
| `resetScene` 0x100009244 | removes the result/flappyBird, re-adds the score labels, sets score 0, bird speed 1, bird physics dynamic false/velocity 0/collision 6, clears 0x5e8/0x5d8/0x5f0, sets 0x5d0=1, runs the idle animation. | A round reset can replace/reset the score label and bird masks. Infinite Score must re-acquire the label and re-base the saved score/label; God/No Pipes must reapply masks on the 0.1 s tick. |
| `spawnPipe` 0x10000a2cc | creates a container (0x10005d000+0x1e0), adds two `makePipe` + one `makeScoreNode`, builds a `moveByX:y:duration:` sequence and runs it on that container; the pipes node (metadata 0x668) is the parent. | Pipes move by per-container actions, not the parent pipes node. Speed must change `container.action.speed`; subtracting from the parent position does not scale the per-container travel (the old implementation was wrong). |
| `update` 0x100007470 | reads the 0x5e0 flag and calls `updateBirdRotation` only. | Bird velocity is not overwritten by the game's per-frame update, so Fly/Auto-flap velocity writes persist; physics moves the bird. |
| `createGroundMovement` 0x100005e9c / `updateSky` 0x10000611c | ground/sky `moveBy` actions. | Confirms the pipes are not moved by the ground/sky actions; the per-container `spawnPipe` action is the speed target. |

The first God Mode pass used `collisionWas & 0x9`; with the dumped bird
collision 6 that evaluates to 0, which would drop all bird contacts. The code
now sets the bird collision/contact to 0x9 and clears obstacle collision/contact.
No Pipes now clears the pipe contact too, because collision 0 alone could still
pair with the bird's contact 6. These are dump-derived fixes, not guesses.

## 4. How this was verified

* IPA downloaded through the authenticated GitHub API (`gh`), not an anonymous
  raw URL (the repo is private).
* `LC_ENCRYPTION_INFO_64` read as `cryptid 0`; no decryption step was needed.
* `llvm-objdump` disassembly of `handleScore`, `gameOver`, `makeBird`,
  `makeGround`, `makePipe`, `spawnPipe`, `makeScoreNode`, `resetScene`,
  `update`, `didBegin` and the bird getter. The exact masks are bird category
  1 / collision+contact 6, ground category 2 / static, pipe category 4 / static
  / contact 1, and score trigger category 8 / collision 0 / contact 1;
  `spawnPipe` shows the per-container moveBy sequence, `resetScene` shows the
  score-label/bird/physics reset, and `update` shows only `updateBirdRotation`.
  Property-offset tables were read from the Mach-O segments
  (`0x10005f5b8` = 8, `0x10005f6c0` = 216, `0x10005f6c8` = 224).
* `Cheats.c` host tests pass when built 32-bit
  (`clang -m32`/armv7 target); the 64-bit build intentionally compiles the
  legacy core to stubs.
* The arm64 tweak is compiled by the GitHub Actions macOS runner; that is the
  real compile check for this environment.

## 5. Limits / not verified here

* No iOS device or SDK in this environment, so runtime behavior (fly/speed/
  gap) is static-analysis plus build-verified, not device-verified. If the
  game overwrites the bird velocity every frame or replaces the pipe
  containers/actions faster than the 0.1 s tick, those cheats need a different
  hook (for example the scene `update` method) rather than a timer. Speed acts
  on the per-container action speed, not the parent pipes node position.
* The score/pipes/bird offsets are valid for this exact 4.5 build. An app
  update can change Swift layout; the panel would then write the wrong memory.
  A production build should re-verify the offsets or use Swift runtime metadata.
* The score label is found by scanning for the topmost numeric label above
  mid-screen. `syncScoreLabel` re-acquires it if `resetScene` recreates it and
  re-bases the saved score/label; if the target has several numeric labels,
  `INF` may appear on a different one and the internal score/high score is
  still correct.
* God Mode sets the bird collision/contact to 0x9 (bird bit 1 + trigger bit 8)
  and clears obstacle collision/contact, leaving the category-8 triggers'
  contact 1 intact, so the bird scores while the pipe/ground contact that
  calls `gameOver` is blocked. No Pipes hides/clears category-4 pipes (both
  masks) and leaves the triggers active, so it scores too. These masks assume
  the dumped categories; a future build that changes them needs re-analysis.
* This is for an app the user owns/authorized to modify; it is not a DRM or
  payment bypass and does not touch other apps.