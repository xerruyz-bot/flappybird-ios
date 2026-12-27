# Flappy Bird 4.5 (arm64 Swift/SpriteKit) — cheat surface analysis

Target: `org.brandonplank.flappybird` 4.5, IPA
`org.brandonplank.flappybird.ipa` from `xerruyz-bot/flappybird-ios`.
IPA sha256: `76877101e96ffbcb2c1f39cce8c665de3645d0bf112834cb3956b49244463a32`.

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
| No Pipes | Hide every category 4/8 node (pipe halves + score triggers) and clear their collision masks. Hiding the triggers also stops scoring. | Restore each node's `hidden` and `collisionBitMask` captured at discovery. |
| God Mode | Clear `collisionBitMask` on every discovered physics node (bird, ground, pipes, triggers). Contact masks are left alone, so scoring still works. | Restore all masks. |
| Infinite Score | Write `2,000,000,000` to the Int64 score at `self+8` every 0.1 s and set the score label to `INF`. The game's `handleScore` keeps incrementing; re-pinning stops overflow and keeps the result board/high score at 2B. | Restore the captured score and label text. |
| High Score | Write `INT32_MAX` to `NSUserDefaults` key `"bestScore"` (the key `ResultBoard.setBestScore:` uses); legacy `score.dat` snapshot kept for compatibility. | Restore both. |
| Fly | Every 0.1 s set the bird's `physicsBody.velocity` to `(0, 320)` using the bird at `self+0xe0`. | Stop writing; the physics body takes over again. |
| Speed | Every 0.1 s subtract 10 pt from the `pipes` container's `position.x` (offset `+0xd8`), additive to the game's own scroll. | Stop subtracting. |
| Big Gap | Discover pipe-pair containers under `pipes`; each pair has two category-4 sprites. Capture their local positions, then shift the upper +26 and lower −26 relative to the base. New pairs are appended; existing bases are preserved. | Restore base positions and clear the pair list. |
| Auto-flap | Every 0.3 s (3rd 0.1 s tick) set the bird's velocity to `(0, 220)`. | Stop writing. |
| Freeze | Set `SKScene.isPaused = YES`; restore the previous value on off. | Restore `isPaused`. |

UI: nine 48 pt rows, panel 572 pt default (max 620), toggles persist under
`fbios.*`, a 0.1 s advanced tick and a 0.5 s discovery sync. The sync adds new
physics nodes (including pipes in later rounds) and re-applies the current
toggles; it never replaces physics bodies or rewrites assets.

## 4. How this was verified

* IPA downloaded through the authenticated GitHub API (`gh`), not an anonymous
  raw URL (the repo is private).
* `LC_ENCRYPTION_INFO_64` read as `cryptid 0`; no decryption step was needed.
* `llvm-objdump` disassembly of `handleScore`, `gameOver`, `makePipe`,
  `spawnPipe`, `makeScoreNode`, `didBegin` and the bird getter; property-offset
  tables read from the Mach-O segments (`0x10005f5b8` = 8,
  `0x10005f6c0` = 216, `0x10005f6c8` = 224).
* `Cheats.c` host tests pass when built 32-bit
  (`clang -m32`/armv7 target); the 64-bit build intentionally compiles the
  legacy core to stubs.
* The arm64 tweak is compiled by the GitHub Actions macOS runner; that is the
  real compile check for this environment.

## 5. Limits / not verified here

* No iOS device or SDK in this environment, so runtime behavior (fly/speed/
  gap) is static-analysis plus build-verified, not device-verified. If the
  game overwrites the bird velocity or the pipes container position every
  frame, those two cheats need a different hook (for example the scene
  `update` method) rather than a 0.1 s timer.
* The score/pipes/bird offsets are valid for this exact 4.5 build. An app
  update can change Swift layout; the panel would then write the wrong memory.
  A production build should re-verify the offsets or use Swift runtime metadata.
* The score label is found by scanning for the topmost numeric label above
  mid-screen. If the target has several numeric labels, `INF` may appear on a
  different one; the internal score is still correct, so the high score/result
  board is unaffected.
* God Mode clears collisions but leaves contact masks, so the bird can still
  score by passing triggers. No Pipes hides the triggers, so it scores 0.
* This is for an app the user owns/authorized to modify; it is not a DRM or
  payment bypass and does not touch other apps.