---
name: verify-window-residence
description: "Check where one kawa window lives and whether a hidden window still has the keyboard. Use when a change touches addView, hideView, unhideView, removeHidden, tileView, untileView, toggleViewTiling, focusView, bringViewToFront, onMapView, or onDestroyView."
---

# Verify window residence

The window is in at most one of the floating, tiled, and hidden lists, a second hide does not add another copy, tile and untile and bring to front and unhide do not delete a missing index, and a hidden window does not have the keyboard.

A minimize or maximize request panics the compositor, or a hidden window keeps receiving keys.

## When a change touches this

Read the diff for any of these in `internal/kawa/view.go`:

- `addView`
- `hideView` and `unhideView` and `removeHidden`
- `tileView` and `untileView` and `toggleViewTiling`
- `focusView` and `bringViewToFront`
- `onMapView` and `onDestroyView`
- the minimize and maximize listeners in `onNewXwaylandSurface` and `addXDGToplevel`

A change that only renames a local, or that edits borders, titles, or layout math, does not touch this check. Anything that changes which list a window is in, or that changes who has the keyboard, does.

## The check

The question is whether one window can be left in two lists, listed twice, deleted from a list it is not in, or hidden while it still has the keyboard. That is a model-checking question. The model is TLA+. TLC is the checker. Java 21 is enough. The pinned jar is TLC 1.7.4.

Read `/statechart` and run it on `WindowResidence.tla`. The config file and the view module sit in this directory. `/statechart` reads the result. Do not copy its flags into this skill. They change between machines.

If `mise` is not installed, set `TLA2TOOLS` to a `tla2tools.jar` of version 1.7.4 and `JAVA` to Java 11 or later. `/statechart` uses those variables.

Each action in `WindowResidence.tla` names the function it stands for. One action is one step in that function. Names match the code.

## The promise

`OneListAndNoHiddenFocus` says three things together. The counts of this one window in `server.views`, `server.tiled`, and `server.hidden` sum to at most one. `crashed` is false, and `crashed` means `slices.Index` returned -1 and `slices.Delete` ran. A hidden window is not `focused`.

`hideView` does check `i >= 0` before it deletes from `server.views`, and then it always appends to `server.hidden`. `tileView`, `untileView`, `bringViewToFront`, and `unhideView` do not have that check. The model does not add one.

The model starts when `addView` has appended the window. It has one window and no exclusive layer. Counts above 2 are outside the constraint. A third copy is the same break as a second copy.

Xwayland `OnAssociate` and `OnDissociate` are not actions. Associate only installs the map listener. Dissociate only destroys that listener. Neither writes the three lists, and neither writes `mapped`. After dissociate, `Mapped()` is false because the surface is gone. That later read is not in the model. `tileView` would return before the index if it saw an unmapped window.

`Surface()` is treated as valid, which is true for an XDG toplevel and for an Xwayland surface after associate. `focusView` therefore does not return at the `Valid` check. A move request while the window is hidden is not an action. It calls `focusView` too, and it can hit the same missing index in `bringViewToFront`.

## What the last run found

The rule fails. TLC stopped on the violation. 11 states generated, 9 distinct, depth 3. The drawing run, which continues so the chart can show the rest of the model, reaches 33 states and 81 steps.

The shortest failure has 2 steps:

0. `addView` has placed the window in the floating list. It is not mapped. It does not have the keyboard.
1. The surface maps and `onMapView` gives it the keyboard. This is a window opened from New, or a window allowed to activate on map. `focusView` calls `keyboardEnter`, then `bringViewToFront`, which finds the window in the floating list.
2. The client asks to minimize. `hideView` moves it to the hidden list. Nothing in `hideView` clears the keyboard.

The hidden window still has the keyboard. `views` is 0, `hidden` is 1, `focused` is true. That is a bug in the code. `hideView` does not give the keyboard to anyone else, and `SetMinimized` on an XDG surface does nothing, so the surface stays mapped.

The same rule fails on longer traces. A second minimize appends another hidden copy, because the append in `hideView` is unconditional. A maximize while the window is hidden and still mapped panics in `tileView`, which deletes a missing floating index. A map that focuses, after a minimize that happened first, panics in `bringViewToFront` for the same reason. Those steps happen in the Go. They are the same promise, not a different bug in the model.

The chart hides two kinds of steps. A maximize while the window is floating and not mapped returns inside `tileView` before the index. Destroy after the promise is already broken is omitted. A map that does not change the lists or the keyboard stays inside one label, and the chart omits it too. On the last run the view hid 20 steps, and 28 steps stayed inside one label.

## Prove a break, then put it back

This check was seen to fail on a scratch that deletes the removal from the floating list. To see that failure:

1. In `hideView`, remove the `slices.Index` on `server.views` and the `if i >= 0` delete. Leave the untile and the append to `server.hidden`.
2. In `HideView`, stop decreasing `views`. When the window is tiled, `untileView` still appends it, so `views` increases by one and `hidden` increases by one. When it is not tiled, `views` stays and `hidden` increases by one. Do not change `OneListAndNoHiddenFocus`.
3. Read `/statechart` on the spec.

The shortest failure is one minimize. The window is still floating and also hidden. `views` is 1 and `hidden` is 1. Restore both files. The rule fails again on the original 2 step path, at the same 9 distinct states, and the drawing run reaches 33 states again.

A failure you can walk through the Go functions, one action per step, is a bug in the code. A failure you cannot walk is a mistake in the model. Fix the model. Leave `OneListAndNoHiddenFocus` as written so a real failure stays visible.

## After the code changes

Update the action that names the step you changed, from the code, before you rerun. Then move the sync commit below forward only if the model still describes the code and you have rerun `/statechart`.

When the code moved and this skill was not used, use `/maintain-formal-verification-skill`.

## Coverage

| Code | Model action |
| --- | --- |
| `addView` | `Init` |
| `onMapView` without focus | `OnMapView` |
| `onMapView` then `focusView` | `OnMapViewAndFocus` |
| `hideView`, including `untileView` when tiled | `HideView` |
| `unhideView` and `removeHidden` | `UnhideView` |
| `toggleViewTiling`, `tileView`, `untileView` | `ToggleViewTiling` |
| `focusView` and `bringViewToFront` for a visible window | `FocusView` |
| `onDestroyView` | `OnDestroyView` |
| Xwayland associate and dissociate | left out |

Sync commit: `fd01c5345d2cadef9a886000873575b004462726`

That commit is the model and this skill, confirmed against `master` at `183c57a28dd95391af3ad5f4910cd6a06929b14f`. The commit that only records this SHA does not change the model. Do not move the sync commit to it.
