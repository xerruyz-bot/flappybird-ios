# XERX mockup & GUI checks

`mockup.html` is the visual reference for the floating XERX panel. Open it in
Safari or Chrome (it uses the local `../assets/flaticon/` images). The page
models a 390×844 iPhone by default and includes test hooks for layout/resize
checks.

## What is modeled

- 56 pt circular floating bird button with a 44 pt inner disc and active badge.
- Panel with a 2 pt animated rainbow border, 1 pt rainbow divider, 2 px rainbow
  accent bar, 22 pt corners and a translucent dark surface.
- “XERX” title with red/cyan glitch slices plus a slow hue/pulse.
- Four 58 pt rows: 34 pt icon tile / 22 pt glyph, name, subline, state dot,
  switch, and a 4 pt rainbow progress bar that is visible and animated only
  while the cheat is active.
- Lower-right 30 pt round resize grip with a yellow triangle. Dragging it
  changes the panel width/height; the grip stays pinned to the bottom-right.
- Reset all, active-count pill/badge, and an idle state.

## Test hooks (console)

```js
window.__guiMetrics()          // panel/handle/phone rects, overflow, icon gaps
window.__resizePanelBy(dx,dy)  // resize from current size
window.__setActive(index,bool)// toggle cheat 0..3
window.__setPhoneSize(w,h)     // resize the simulated phone
```

## Verified layout results

At 390×844 the panel is 366×382, the handle is inside the panel/phone, content
ends at 352/361, and there is no overflow. Growing to 502 pt tall keeps the
handle attached and content in bounds. At 320×568 the panel clamps to 296 wide
and still fits. At 430×932 it returns to 366 wide. Toggling rows updates the
pill/badge and progress visibility; Reset all returns to zero active.

The real Objective-C implementation uses the same structure: 34 pt icon tiles,
30 pt resize grip, 280–420 × 382–620 pt clamps, and a `clampPanelSize` pass in
`layoutPanel` so rotation/narrow screens cannot leave the panel off-screen.

Icon credits and license notes are in [`ICON_CREDITS.md`](ICON_CREDITS.md).