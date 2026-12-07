---
name: verify-window-animation
description: "Check how one kawa window is drawn as it opens, hides, and closes, and that its closing animation starts only where the window was on screen. Use when a change touches onMapView, onDestroyView, startClosing, view.shown, hideView, unhideView, startHideTween, the overview's Rearrange or exit, renderViews, or renderClosing."
---

# Verify window animation

When a window goes away, kawa draws it closing in the place it was. That is the `closing` list, which `startClosing` fills and `renderClosing` draws. The promise: a closing animation starts only for a window that was drawn where it rests at that moment.

If kawa breaks it, a window the user could not see flashes as it closes. A window that was unmapped has empty `Bounds()`, and wlroots fills the whole output for an empty rect, so the flash covers the screen in the border color.

## When a change touches this

Read the diff for any of these:

- the commit listener in `addXDGToplevel`, `onMapView`, `onDestroyView`, `hideView`, `unhideView`, `tileView`, and `untileView` in `internal/kawa/view.go`, and the `shown` and `tween` fields on `View`
- `startClosing`, `startHideTween`, `startBoundsTween`, `startOpenTween`, `hiding`, and `closingView` in `internal/kawa/tween.go`
- `renderViews`, `renderClosing`, and `arrangedViews` in `internal/kawa/render.go`
- `startOverview`, `Rearrange`, `arrangeOverview`, and `exit` in `internal/kawa/overview.go`
- any new listener for a view's unmap

A change that only edits durations, easing, or colors does not touch this check. Anything that changes when `startClosing` runs, when a hidden window is drawn, or what a view's lists or `Mapped()` say when the view is destroyed, does.

## The check

The question is whether some order of map, unmap, hide, overview, and destroy reaches a closing animation for a window that was not drawn. That is a model-checking question. The model is TLA+. TLC is the checker. Java 21 is enough. The pinned jar is TLC 1.7.4.

Read `/statechart` and run it on `WindowAnimation.tla`. The config file and the view module sit in this directory. `/statechart` reads the result. Do not copy its flags into this skill. They change between machines.

If `mise` is not installed, set `TLA2TOOLS` to a `tla2tools.jar` of version 1.7.4 and `JAVA` to Java 11 or later. `/statechart` uses those variables.

Each action in `WindowAnimation.tla` names the function it stands for. One action is one step in that function. Names match the code.

## What holds

`ClosingStartsWhereDrawn` says that when `startClosing` ran for the window, the window was mapped, in `server.views` or `server.tiled`, and drawn outside the overview at the moment `onDestroyView` ran.

The model has one window, after `addView` put it in `server.views`, and the following state:

- its list: floating, tiled, or hidden
- `Mapped()` and `shown`
- whether a hide tween is running
- whether the overview is open, and whether it gave the window a slot

"Normal" stands for every mode that is not the overview. Tween timing is not state: a tween is running or done. The open and bounds tweens only change where the window is drawn, not whether, so they are not variables. `XdgClientUnmaps` is an XDG commit with no buffer. The commit listener sees the surface unmapped and clears `shown`. `XwaylandWithdraws` is an X11 window unmapped while it lives on, so Xwayland dissociates and only `Mapped()` changes. Either way the view stays in its list. A window destroyed while mapped is unmapped first, by wlroots for XDG and by the X11 UnmapNotify for Xwayland, with no frame between, so `OnDestroyView` is both steps. `OverviewReplaced` is `startMove`, `startBorderResize`, or `startBorderResizeFrom` while the overview is open, which `verify-pointer-modes` shows can happen. The search is 56 distinct states.

## What the last run found

`ClosingStartsWhereDrawn` fails on the fix commit (see the sync line), on the Xwayland path only. The shortest path has 3 steps:

0. Not mapped yet.
1. The window maps. `onMapView` sets `view.shown`.
2. The X11 window is withdrawn and the client lives on. Xwayland dissociates, `Mapped()` is false, and `shown` stays set.
3. The window is destroyed. `onDestroyView` sees `shown`, so `startClosing` runs where the window used to be.

A live replay showed it. An X11 window was withdrawn, and a second later it was destroyed. Its border then shrank where it had been. A mapped X11 window that was destroyed shrank with no gap.

This is left as it is on purpose. wlroots dissociates an X11 window before it destroys it on every close, so a dissociate cannot tell a withdraw from a close. Clearing `shown` on a dissociate would take away every X11 window's closing animation. Starting the animation at the unmap would animate windows that only hide. Both change what the user sees, so the choice is the maintainer's.

### Fixed: closing animation for an unmapped XDG window

`76f7ac7` also failed on the XDG path: map, commit with no buffer, then destroy. The screen under the status bar filled with the border color for about 120 ms, because the unmapped surface has empty bounds. It was introduced in `a9680d8` (#34). `view.shown` meant "mapped once". Now the commit listener in `addXDGToplevel` clears it when a commit leaves the surface unmapped. `XdgClientUnmaps` models that, and with `XwaylandWithdraws` removed the rule holds on 36 states. After the fix, nothing is drawn.


A failure you can walk through the Go, one action per step, is a bug in the code. A failure you cannot walk is a mistake in the model. Fix the model. Do not weaken `ClosingStartsWhereDrawn` so that a real failure disappears.

## Prove a break, then put it back

Run these on a scratch copy outside the repo. Leave the rule as written, and do not commit the scratch.

1. Remove `XwaylandWithdraws` from `Next`. The rule holds on 36 states. Then make `XdgClientUnmaps` keep `shown`, as if the commit listener did not clear it. It fails in three steps: map, the XDG client unmaps, then destroy. Restore `shown' = FALSE`.
2. In that copy, drop `list # "hidden"` from the `closing'` condition in `OnDestroyView`, as if `onDestroyView` lost its `isViewHidden` check. It fails in three steps: hide, map, then destroy.
3. Restore that condition, then drop `mode # "overview"`, as if the `ViewArranger` check were gone. It fails in three steps: map, the overview opens, then destroy.

## After the code changes

Update the action that names the step you changed, from the code, before you rerun. Then move the sync commit below forward only if the model still describes the code and you have rerun `/statechart`.

When the code moved and this skill was not used, use `/maintain-formal-verification-skill`.

## Coverage

| Code | Model action |
| --- | --- |
| `onMapView` sets `shown`, `startOpenTween`, deferred `Rearrange` | `OnMapView` |
| `addXDGToplevel` commit listener, a commit with no buffer | `XdgClientUnmaps` |
| Xwayland dissociate, no kawa handler for the view | `XwaylandWithdraws` |
| `hideView`, `startHideTween` outside the overview | `HideView` |
| `unhideView`, `startBoundsTween` from half size | `UnhideView` |
| `toggleViewTiling`, `tileView`, `untileView` | `ToggleViewTiling` |
| `onFrame` once the hide tween is done, `hiding` | `HideTweenDone` |
| `startOverview` then `Rearrange` | `StartOverview` |
| `inputModeOverview.exit` | `ExitOverview` |
| `startMove`, `startBorderResize`, `startBorderResizeFrom` from the overview | `OverviewReplaced` |
| `onDestroyView`, `startClosing` | `OnDestroyView` |

Sync commit: `5ecc7eddc95098f16f118c3e7a9ac5cc31539d25`

That commit is the model and this skill, confirmed against the code at `65c6dbf18450f29332e298ab10ff01120ab08593`. The commit that only records this SHA does not change the model. Do not move the sync commit to it.
