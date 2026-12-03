# Overview

The overview (`internal/kawa/overview.go`) scales every mapped window, hidden ones included, into a grid on the usable area of the output under the cursor, below the status bar and any layer-shell exclusive zones. Tiled windows come first, then floating, then hidden; each row is ordered left to right by where the windows are, and the column count is the one that shows them largest. Windows are never drawn larger than they are. Windows slide between their places. Leaving slides every window that is not hidden back to where it was, since only where they are drawn changes, and shrinks each hidden window away with the hide animation. Hiding or closing a window while the overview is open starts no animation: the window stays in the grid if it is hidden, and is gone at once if it closed. While it is open, a 45% black scrim covers the wallpaper and bottom layer-shell surfaces, under the windows, and fades in and out over 150 ms. The status bar stays bright.

## Sub-features

- `overview-open` — the main-menu item `Overview` (item 5), or pressing and releasing a Super key with nothing else pressed, opens it.
- `overview-close` — Escape or another lone Super tap closes it without changing focus. While it is open, kawa takes every key press, so no key reaches a window.
- `overview-hover` — the window under the pointer gets a red ring just outside its slot, and the cursor changes.
- `overview-focus` — releasing a button on a window focuses and raises it and closes the overview. On a hidden window it shows the window again.
- `overview-empty-click` — releasing a button on empty space closes the overview and keeps the old focus.
- `overview-live` — a window that maps or is destroyed while the overview is open makes it lay the grid out again. A hidden window grows into its slot, as in unhide. A window that is destroyed draws no close animation, and one that hides stays in the grid without the hide animation.
- `overview-exit-hidden` — leaving the overview shrinks each hidden window away over 150 ms, the hide animation, while the others slide back.

## How to get to it (user POV)

- Right-click empty desktop or the status bar and choose `Overview`, or tap Super.
- Click a window to go to it, or press Escape or Super again to go back.

## Driving it with process + Wayland client

Preconditions: `compositor-boot` proven; three or more windows from `New` (window-menu.md), with one tiled (maximize.md) and one hidden (window-management.md `hide`) so all three groups show. Use `barmenu` from SKILL.md Drive.

- `overview-open`: `$shot overview-before`, then `barmenu 5`; `$shot overview-menu-open` shows every window, including the hidden one, scaled into a grid below the bar, with the desktop behind them dimmed and the bar still bright.
- `overview-close`: `xdotool key Escape`; `$shot overview-escape-closed` matches `overview-before`. With the pointer over a window, `xdotool key super`; `$shot overview-super-open-hover` shows the grid and the ring. `xdotool key super` again; `$shot overview-super-closed`.
- Combinations do not open it: `xdotool key super+a` (`$shot overview-super-a`), and `xdotool keydown super mousemove --window "$wid" 600 10 mousedown 3` opens kawa's menu, not the overview (`$shot overview-super-rpress`); `xdotool mousemove --window "$wid" 1000 700 mouseup 3 keyup super` cancels it and the overview stays closed (`$shot overview-super-rrelease`).
- `overview-hover`: open it, `xdotool mousemove --window "$wid" X Y` onto the hidden window's slot; `$shot overview-hover-hidden` shows the ring around it.
- `overview-exit-hidden`: with a hidden window in the grid and a capped frame grab running (SKILL.md Evidence), `xdotool key Escape`. The hidden window's slot shrinks to about half its size over about eight frames at 60 fps and is gone; a `$shot` after `sleep 0.3` shows no trace of it.
- `overview-focus`: click a window other than the focused one in the grid; `$shot overview-click-focus` shows it on top with its title in the bar. Open it again and click the hidden window: it is shown and focused (`$shot overview-click-hidden`). Its menu entry is gone (`$shot overview-menu-after-unhide`).
- `overview-empty-click`: open it, click a gap between slots; `$shot overview-empty-click` shows the windows back in place with the same bar title.
- `overview-live`: with the overview open, `xdotool type lost` changes no terminal (`$shot overview-typed`). `bgc t3 weston-terminal`: the grid is laid out again with the new window (`$shot overview-live-map`). To see a destroyed window leave without a close animation, start `bgc cl1 "$VERIFY_KAWA_ACTIVATION_CLIENT" closeme self 100`, open the overview, and `kill` that PID with a frame grab running: the window's color is gone by the fifth frame and the border color never shows where it was. A client that minimizes itself on map (`env ACTIVATION_CLIENT_MINIMIZE=1`) maps into the open overview as a hidden window and grows into its slot; kawa starts no hide tween there (`hideView` in `internal/kawa/view.go`). A client that minimizes after it has been shown is not available, so the hide-while-open path for an already visible window is not driven live.
- With a `waybar` panel (layer-shell.md), the grid starts below it (`$shot overview-with-panel`).

## Gotchas

- A Super tap only counts when Super is the only key down and no button is pressed or wheel scrolled while it is down. `xdotool key super` works; a held Super with anything else does not open it.
- Slots are scaled copies, so read slot positions from a screenshot before you click. The window under the pointer when the overview opens is already hovered.
- The hover ring and the attention border use the same red, so a hovered window that wants attention looks the same as one that does not. That is a product gap.
- kawa takes every key while the overview is open, so typed text is dropped, not delivered after it closes.
