# Status bar

A bar across the top of the primary output shows the focused window's title, kept up to date when the title changes. A left or right press on it opens kawa's menus. README marks a clock as done. The bar does not draw one.

## Sub-features

- `bar-chrome` — bar region (`StatusBarHeight`) drawn each frame on the status-bar output.
- `focused-title` — the bar shows the focused window's title and follows title changes. It is empty while a layer surface (a launcher) has the keyboard.
- `bar-menus` — left-press → system menu (`Log Out`); right-press → main menu.
- `time-display` — README marks it done. The bar does not draw a clock.

## How to get to it (user POV)

- Start kawa; look at the top of the compositor window.
- Focus a window, or let it change its title; the bar follows.
- Left-click the status bar for the system menu (`Log Out`); right-click it for the main menu.

## Driving it with process + Wayland client

Preconditions: `compositor-boot` proven.

- `bar-chrome`: `$shot status-bar-boot` after boot shows the bar across the top.
- `focused-title`: map a window (window-menu `New`), then `$shot status-bar-title`. The bar shows its title. A GTK app that changes its title (clicking entries in `gtk4-demo`) changes the bar.
- `bar-menus`: `xdotool mousemove --window "$wid" 600 10 mousedown 3` → main menu (`$shot status-bar-right`); `mousedown 1` → `Log Out` (`$shot status-bar-left`). Move below the menu before releasing to cancel (`$shot after-bar-cancel`).
- `time-display`: not implemented; report it as such.
- Do not call `SetTitle` from a test helper and call that proof.

## Gotchas

- Title updates run from focus and title handlers. There is no log line to grep. The frame only draws the current texture.
- A left or right press with Y ≤ `StatusBarHeight` (or with Logo held) opens a menu: left → system, right → main (`internal/kawa/mode.go`). Other buttons do not.
- Releasing button 1 without moving selects `Log Out` and shuts kawa down.
- A layer-shell panel (waybar) is placed below kawa's bar, not over it.
