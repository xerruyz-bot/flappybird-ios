# flappybird-ios

A Theos tweak for the legacy 32-bit Flappy Bird on jailbroken iOS. It installs a
floating "Astroboy" panel with animated title, screen-aware sizing, and
minimize/restore through a floating icon.

## GUI behaviour

- Floating "A" icon in the bottom-right corner.
- Tap it to open the panel; the "–" control minimizes it back to the icon.
- Panel width adapts to the screen (max 420 pt on large tablets, 260 pt floor)
  and keeps its height in sync; it also re-lays out after orientation changes.
- Title "Astroboy" animates continuously: hue shift between cyan and violet
  plus a subtle pulse, with a soft glow.
- Panel is a blurred glass card with a gradient accent bar, rounded 22 pt
  corners and a hairline border; rows use tinted switches and secondary text
  for the status line.
- Open/close use a damped spring (or instant when Reduce Motion is on) and
  fire a light haptic.
- The floating icon is a gradient circle with a glow and a slow pulse.
- Toggles persist in `NSUserDefaults` under the `fbios.*` keys.

## Cheats in this build

| Toggle | Behaviour |
| --- | --- |
| No Pipes | Rewrites `atlas.txt`, setting `pipe_*` values `52 -> 0` and `270 -> -300` |
| High Score | Best-effort 4-byte write `0x9B 00 00 00` to `score.dat` |
| Infinite Score | Not implemented; reports "hook required" |
| God Mode | Not implemented; reports "hook required" |

The last two need class/selector names from your exact IPA. Add them in
`applyToggle` once you have them from a class dump; do not guess names.

## Build

Requires Theos and an iOS toolchain. Locally on macOS:

```sh
make clean
make
```

CI builds on `macos-15` and publishes a `fbios-latest` release with the `.dylib`
(see `.github/workflows/build.yml`). The dylib is unsigned; on a jailbroken
device Substrate/ElleKit loads it, no code signing needed.

## Limits

- Target is Flappy Bird 1.2/1.4, 32-bit only. It will not launch on iOS 14+.
- The tweak must be injected into an app you own or are authorized to modify
  (jailbreak, or a patched build of your own copy).
- File writes depend on the app container being writable; on a stock IPA the
  bundle is read-only, which is why the status line reports that case.
- This is not a DRM or payment bypass and does not touch other apps.

## Research notes

- Real `.mm` tweak sources exist and are good templates: `asasec/ios-jailed-runtime-offset-patching-and-hooking` (Tweak.mm + Makefile that includes `$(THEOS)/makefiles/common.mk` before `tweak.mk`, TARGET/ARCHS/FINALPACKAGE set) and `MJx0/KittyMemory/example-ios` (Tweak.mm, C++17, rootless scheme). This project's Makefile follows that include order.
- Offline pipe/score mods for the iOS build are documented as editing
  `atlas.txt` (pipe entry values) and `score.dat` (hex), not as binary patches.
- A matching reconstruction of Flappy Bird 1.2 for iOS exists
  (6a6179/flappy-bird-decomp, 181 functions, ARMv7/ARMv7s), useful for finding
  real method names before hooking behaviour cheats.
- Prior art for Theos tweaks against this game exists (e.g. FlappyHats for
  iOS 6), which confirms the tweak/deb route for the legacy build.