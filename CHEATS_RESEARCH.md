# Flappy Bird iOS cheat research (2026-12-27)

## What game are we actually hacking?

The original Flappy Bird for iOS was made by Dong Nguyen / .Gears, released in
2013, and removed from the App Store on 10 February 2014. Old store listings
show versions up to 1.5, but the original was not updated after removal; the
matching decompilation in this repo is version 1.2. There is no current official
Flappy Bird iOS release with live updates. Clones and reuploads (for example
"Flappy Bird Family" and various "Cute birdie" apps) have different code, save
formats, and difficulty; a cheat that works on one is not guaranteed to work on
another.

The original is a 32-bit ARMv7/ARMv7s OpenGL ES 2 game. iOS 11 and later do not
run 32-bit apps natively. LiveContainer/LiveExec32 can run some 32-bit IPAs on
modern iOS, but this is still experimental: the current LiveContainer 3.8.0
release notes (July 2026) list 32-bit app support as removed, and LiveExec32 is
a separate work-in-progress runtime. Audio and compatibility can break. A
theos tweak injected into an emulated 32-bit process is not guaranteed to behave
like a tweak in a native app.

This repo has two different targets:

* **arm64 SpriteKit build** — the current dylib. It finds an `SKView`, scans for
  pipe nodes and a score label, and applies the UI toggles. This targets a
  SpriteKit game/rebuild, not the original OpenGL engine.
* **legacy 1.2 ARMv7 core** — `Cheats.c` against the reconstructed `Game`
  structs. It is host-tested but not wired into the arm64 dylib. It needs a
  verified `game_frame` hook for a specific IPA; do not hook an unverified
  address.

## Cheats that are known/real for original 1.2

| Cheat | Mechanism | Practical notes |
| --- | --- | --- |
| No pipes | Edit `atlas.txt` pipe texture/geometry: `pipe_up`/`pipe_down` width from 52 to 0 (invisible) or 5 (thin), and/or move the y position (commonly 270 to -300) so the hitbox sits below the ground. Or hide pipe nodes / clear their collision at runtime. | Back up `atlas.txt` first. Asset updates or a different build can change the numbers. This is a static file edit, not a universal toggle. |
| God mode | Runtime memory/hook on the bird's collision/hit state, gravity, or pipe hitboxes; some mods narrow the pipe gap instead. | "Flap Hack" narrows gaps and is not true invincibility: reports say pipes still exist/hit and the ground can still kill. The legacy C core repairs the post-frame collision and drops the queued game-over event, but only with a verified hook. |
| Infinite score | Increment `engine.score`/`best_score` every frame in the game loop (legacy C core does this), or edit the score value in memory. | A static `score.dat` edit changes the saved high score, not the live score. Memory offsets are build-specific. The arm64 UI only pins the visible score label to `INF`; it does not increment the internal score. |
| High score | Edit `score.dat`, which is two int32 values: `best`, `plays`. Or change the app's defaults/plist key used by that build. | Back up the file/defaults. On Android the equivalent is often `SharedPreferences/FlappyBird.xml`; iOS uses the app's `score.dat`/defaults depending on build. The arm64 toggle writes `score.dat` and `NSUserDefaults` `bestScore`; the target must read those. |
| Fly / no gravity | Zero or reduce `bird->gravity`/`velocity`, or hook the flap/gravity update. | Not implemented in the current UI. Useful for testing but can make the bird float out of the playfield. |
| Speed | Scale `Game.speed` or the scroll/pipe movement. | Not implemented in the current UI; affects difficulty and score timing. |
| Big gap | Increase `PipeGap` or change pipe y positions/gap generation. | Not implemented in the current UI; changes level layout. |
| Auto-flap | Call the bird flap repeatedly on a timer/hook. | Not implemented in the current UI; can be tuned to the gap rhythm. |
| Freeze | Set speed to zero / pause the update loop, then restore. | Not implemented in the current UI. |

The `Cheats.c` core covers the first four for the reconstructed 1.2 engine:
it freezes pipe x positions, repairs collisions after `game_frame`, increments
score while playing, and round-trips `score.dat`. It does not implement fly,
speed, big gap, auto-flap, or freeze; those remain future hooks.

## What the current arm64 build actually does

* **No Pipes / God Mode:** `isPipeNode` accepts an `SKSpriteNode` whose name
  contains "Pipe" or whose physics body has collision category bit 4. It tracks
  those nodes, hides them (No Pipes), and/or clears their `collisionBitMask`
  (God Mode). It does not modify the bird, ground, ceiling, or other bodies.
  If no nodes match, the panel now reports "hook required · no pipe nodes
  found" instead of claiming success.
* **Infinite Score:** it finds a numeric `SKLabelNode` above the scene midpoint
  and pins its text to `INF`. That is a display change. The underlying score
  is not incremented in the arm64 path. The status says "display only".
* **High Score:** reads/writes `Documents/score.dat` (two int32 best/plays) and
  `NSUserDefaults` `bestScore`, saving/restoring the originals. This works only
  if the target app actually reads those locations; a clone may use a different
  save file or key.
* The 0.5 s sync timer only discovers new pipe nodes and refreshes the score
  label; it does not rewrite physics bodies every tick. The legacy C core is
  separate and is not called by the arm64 build.

## How to test on your build

1. Record the exact app name/version, iOS version, and whether you are using a
   jailbroken device, rootless jailbreak, or LiveContainer/LiveExec32.
2. Install the tweak, open the panel, and toggle one cheat at a time. Watch the
   actual score, pipes, and game-over state — not just the switch.
3. If the status says "hook required", the scene/nodes/score label do not match
   the expected names/physics category. That is a target compatibility limit,
   not a bug in the switch state.
4. For original 1.2, use a known IPA and a file manager; back up `atlas.txt`
   and `score.dat` before editing. Test with the app closed, then relaunch.
5. Memory-editor offsets and hook addresses are build-specific. Generic guides
   and offsets from another version/IPSW can corrupt the app or silently do
   nothing. Verify the signature/symbol before hooking.

## Sources

* IGN, "IPhone Cheats — Flappy Bird" (atlas pipe values, backups):  
  https://www.ign.com/wikis/flappy-bird/IPhone_Cheats
* Reddit r/jailbreak, "How to ACTUALLY mod Flappy Bird - Get 1000's"  
  (pipe width/position edits, score.dat hex):  
  https://www.reddit.com/r/jailbreak/comments/1x30vy/guide_how_to_actually_mod_flappy_bird_get_1000s/
* Gadget Hacks, "How to Cheat at Flappy Bird — iOS & iPhone":  
  https://ios.gadgethacks.com/how-to/cheat-flappy-bird-0150943/
* LiveContainer releases / LiveExec32 (32-bit support status and runtime):  
  https://github.com/LiveContainer/LiveContainer/releases  
  https://github.com/LiveContainer/LiveExec32
* Wikipedia / BBC on the original removal and 32-bit iOS 11 cutoff:  
  https://en.wikipedia.org/wiki/Flappy_Bird  
  https://www.bbc.com/news/technology-26114364
* This repo's `DESIGN.md` cheat surface and `tests/test_cheats.c` for the
  reconstructed 1.2 engine.