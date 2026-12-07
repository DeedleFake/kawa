---
name: verify-window-animation
description: "Check how one kawa window is drawn as it opens, hides, and closes, and that a window closed while it isn't visible plays no closing animation. Use when a change touches onMapView, onDestroyView, startClosing, view.shownFrame, updateShown, onFrame, hideView, unhideView, startHideTween, the overview's Rearrange or exit, renderViews, or renderClosing."
---

# Verify window animation

When a window goes away, kawa draws it closing in the place it was. That is the `closing` list, which `startClosing` fills and `renderClosing` draws. The promise, in the user's words: a window that is closed while it isn't visible plays no animation. A visible window still does.

`view.shownFrame` carries it: the outside edge of the view's border, as the last frame drawn had the view on screen, or empty if that frame didn't have it. `updateShown` sets it after each frame, from `restFrame`, which reads `Bounds()`. `onDestroyView` starts the animation only when `shownFrame` is not empty, the view isn't hidden, and the overview isn't open. `startClosing` starts from `shownFrame`, not from `Bounds()`.

If kawa breaks it, a window the user could not see flashes as it closes. An XDG surface that was unmapped has empty `Bounds()`, because the null-buffer commit resets its geometry, and wlroots fills the whole output for an empty rect, so the flash covers the screen in the border color.

## When a change touches this

Read the diff for any of these:

- the commit listener in `addXDGToplevel`, `updateShown`, `onMapView`, `onDestroyView`, `hideView`, `unhideView`, `tileView`, and `untileView` in `internal/kawa/view.go`, and the `shownFrame` and `tween` fields on `View`
- `restFrame`, `startClosing`, `startHideTween`, `startBoundsTween`, `startOpenTween`, `hiding`, and `closingView` in `internal/kawa/tween.go`
- `onFrame`, `renderViews`, `renderClosing`, and `arrangedViews` in `internal/kawa/render.go`
- `startOverview`, `Rearrange`, `arrangeOverview`, and `exit` in `internal/kawa/overview.go`
- any new listener for a view's unmap

A change that only edits durations, easing, or colors does not touch this check. Anything that changes when `startClosing` runs, when a hidden window is drawn, or what a view's lists or `Mapped()` say when the view is destroyed, does.

## The check

The question is whether some order of map, unmap, hide, overview, and destroy reaches a closing animation for a window that was not on screen, or one that has no bounds to start from. That is a model-checking question. The model is TLA+. TLC is the checker. Java 21 is enough. The pinned jar is TLC 1.7.4.

Read `/statechart` and run it on `WindowAnimation.tla`. The config file and the view module sit in this directory. `/statechart` reads the result. Do not copy its flags into this skill. They change between machines.

If `mise` is not installed, set `TLA2TOOLS` to a `tla2tools.jar` of version 1.7.4 and `JAVA` to Java 11 or later. `/statechart` uses those variables.

Each action in `WindowAnimation.tla` names the function it stands for. One action is one step in that function. Names match the code.

## What holds

- `ClosingStartsWhereDrawn`: `startClosing` ran only if the last frame drawn had the window on screen. It counts a mapped window in a slot, at rest, or shrinking away.
- `ClosingStartsFromShownFrame`: `startClosing` started from the rect that the last frame drew the window at. It never started from `Bounds()` read at destroy, which is empty for an XDG window that was unmapped and has not mapped since, and it never started from an overview slot.
- `ClosingStartsAtRest`: `startClosing` did not run for a hidden window or while the overview was open, because both draw the window away from where it rests.

The model has one window, after `addView` put it in `server.views`, and the following state:

- its list: floating, tiled, or hidden
- `Mapped()` and `shownFrame`: none, or the rect `updateShown` read from `Bounds()`
- whether a hide tween is running
- whether the overview is open, and whether it gave the window a slot
- whether the last frame had it on screen, whether an XDG unmap reset its geometry (`Bounds()` is empty), and the rect that `startClosing` started from

"Normal" stands for every mode that is not the overview. Tween timing is not state: a tween is running or done. The open and bounds tweens only change where the window is drawn, not whether, so they are not variables.

- `FrameDrawn` is `onFrame` followed by `updateShown`. It is the only step that sets `shownFrame`, to `Bounds()` for a mapped window that isn't hidden, even when the overview drew it in a slot. `OnMapView` does not, so a window that maps and is destroyed before a frame plays no animation.
- `XdgClientUnmaps` is an XDG commit with no buffer. It resets the geometry. kawa does nothing else, so `shownFrame` keeps what the last frame recorded.
- `XwaylandWithdraws` is an X11 window unmapped while it lives on, whether by `XWithdrawWindow` or a plain `XUnmapWindow`. Xwayland dissociates, and only `Mapped()` changes.
- A window destroyed while mapped is unmapped first, by wlroots for XDG and by the X11 UnmapNotify for Xwayland, with no frame between. `OnDestroyView` is both steps.
- `OverviewReplaced` is `startMove`, `startBorderResize`, or `startBorderResizeFrom` while the overview is open, which `verify-pointer-modes` shows can happen.

The search is 168 distinct states.

## What the last run found

All three rules hold. Two bugs came before this, both from #34, and both are fixed.

- **An XDG window unmapped, then destroyed.** The screen under the status bar filled with the border color for about 120 ms, because `shown` only meant "mapped once". A first fix cleared it in the commit listener. That fix made a window that unmaps and is destroyed in one batch vanish with no animation. `shownFrame` replaces it: the destroy starts from the rect the last frame recorded, so that window shrinks from where it was.
- **An X11 window withdrawn, then destroyed.** The border shrank where the window had been. wlroots dissociates an X11 window on every close, and `wlr_xwayland_surface.withdrawn` is true at destroy either way, so no event separates a withdraw from a close. Only a frame does. `updateShown` clears `shownFrame` after a frame draws the window unmapped.

`shownFrame` holds the rest rect, not where the overview drew the window. A destroy while the overview is open starts no animation. A destroy after it closes and before the next frame starts from the rest rect, where the overview's exit tween is heading. The model has no tween position, so it checks only that the rect is the rest rect.

An X11 window that is withdrawn and destroyed with no frame between is visible until the destroy, so it still animates. That follows the rule, because the last frame drawn showed it.

Live replays drove an XDG and an X11 client through each case. A withdraw, a plain `XUnmapWindow`, and an XDG unmap, each followed by a later destroy, drew nothing. A normal close of either kind shrank, and an unmap and destroy in one batch shrank for both kinds, in the same place as a normal close. A close with the overview open drew no animation.

A failure you can walk through the Go, one action per step, is a bug in the code. A failure you cannot walk is a mistake in the model. Fix the model. Do not weaken `ClosingStartsWhereDrawn` so that a real failure disappears.

## Prove a break, then put it back

Run these on a scratch copy outside the repo. Leave the rules as written, and do not commit the scratch.

1. In `FrameDrawn`, make `shownFrame'` keep its old value instead of `"none"` when the window is unmapped or hidden, so a frame never clears it. `ClosingStartsWhereDrawn` fails in five steps: map, a frame, the XDG client unmaps, a frame, then destroy.
2. In `OnMapView`, set `shownFrame' = "rest"`. `ClosingStartsWhereDrawn` fails in two steps: map, then destroy.
3. In `OnDestroyView`, set `closingRect'` to `Bounds` instead of `shownFrame`, as if `startClosing` read the geometry at destroy. `ClosingStartsFromShownFrame` fails in four steps: map, a frame, the XDG client unmaps, then destroy.
4. In `FrameDrawn`, record `"slot"` instead of `Bounds` while the overview is open. `ClosingStartsFromShownFrame` fails in five steps: map, the overview opens, a frame, the overview closes, then destroy.
5. Drop `list # "hidden"` from the `closing'` condition in `OnDestroyView`. `ClosingStartsAtRest` fails in four steps: map, a frame, hide, then destroy.
6. Restore that, then drop `mode # "overview"`. `ClosingStartsAtRest` fails in four steps: map, a frame, the overview opens, then destroy.

A rule can also pass because nothing ever closes. In a scratch copy, check the invariant `~closing`. It fails in three steps: map, a frame, then destroy.

## After the code changes

Update the action that names the step you changed, from the code, before you rerun. Then move the sync commit below forward only if the model still describes the code and you have rerun `/statechart`.

When the code moved and this skill was not used, use `/maintain-formal-verification-skill`.

## Coverage

| Code | Model action |
| --- | --- |
| `onMapView`, `startOpenTween`, deferred `Rearrange` | `OnMapView` |
| `onFrame`, `updateShown`, `restFrame` | `FrameDrawn` |
| a commit with no buffer, where the `addXDGToplevel` commit listener does nothing for it | `XdgClientUnmaps` |
| Xwayland dissociate, no kawa handler for the view | `XwaylandWithdraws` |
| `hideView`, `startHideTween` outside the overview | `HideView` |
| `unhideView`, `startBoundsTween` from half size | `UnhideView` |
| `toggleViewTiling`, `tileView`, `untileView` | `ToggleViewTiling` |
| `onFrame` once the hide tween is done, `hiding` | `HideTweenDone` |
| `startOverview` then `Rearrange` | `StartOverview` |
| `inputModeOverview.exit` | `ExitOverview` |
| `startMove`, `startBorderResize`, `startBorderResizeFrom` from the overview | `OverviewReplaced` |
| `onDestroyView`, `startClosing` from `shownFrame` | `OnDestroyView` |

Sync commit: `65dd66d89ae9ae06e25d2beaf5cf2cb2f3f11a8d`

That commit is the model and this skill, confirmed against the code at `4bbd45cf28e9bb7096b478ef3c841e3738176578`. The commit that only records this SHA does not change the model. Do not move the sync commit to it.
