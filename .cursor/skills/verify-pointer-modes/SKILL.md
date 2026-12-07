---
name: verify-pointer-modes
description: "Check kawa's input modes: a pointer button or key release reaches the seat only after its press, and the overview dim is on only while the overview is open. Use when a change touches input modes, onCursorButton, onKeyboardKeyPressed or onKeyboardKeyReleased, superTap, the overview or its scrim, a menu callback, an XDG or Xwayland move or resize request, or onMapView's New-box arm."
---

# Verify pointer modes

kawa's input mode decides what a button press, a button release, and a key do. This check covers four promises about that state machine:

- A button release is delivered to the seat only after that button's press was delivered.
- A key release is delivered only after that key's press was delivered.
- The overview dim (`server.overviewScrim`) is on, or fading in, only while the overview is open.
- The overview is never open without its dim.

An unmatched button release does not reach a client. wlroots 0.20.2 returns before sending a release for a button that is not already in the seat's pressed list. Keys have no such filter: `wlr_seat_keyboard_send_key` sends every call to the focused client.

## When a change touches this

Read the diff for any of these:

- `onCursorButton`, `onCursorAxis`, `onKeyboardKeyPressed`, `onKeyboardKeyReleased`, and the `KeyPresser` and `SuperTapper` interfaces in `internal/kawa/input.go`
- the input modes and `startNormal`, `startMenu`, `startMove`, `startBorderResize`, `startBorderResizeFrom`, `startSelectView`, `startResize`, and `startNew` in `internal/kawa/mode.go`
- `CursorButtonPressed`, `CursorButtonReleased`, `KeyPressed`, and `SuperTapped` on those modes
- the main menu and system menu callbacks, `exec`, and `onExited` in `internal/kawa/server.go`
- `startOverview` and `inputModeOverview` in `internal/kawa/overview.go`
- `startOverviewScrim`, and `scrimTween`, in `internal/kawa/tween.go`, and `renderOverviewScrim` in `internal/kawa/render.go`
- `onDestroyView`, `onMapView`, and the XDG and Xwayland `OnRequestMove` and `OnRequestResize` handlers in `internal/kawa/view.go`

A change that only renames a cursor image, or changes the dim's color or duration, does not touch this check. Anything that adds or removes a `PointerNotifyButton` or `KeyboardNotifyKey` call, changes which mode is active when a button or key comes up, or starts or stops the scrim, does.

## The check

The question is whether some order of pointer, keyboard, and client events reaches a bad state. That is a model-checking question. The model is TLA+. TLC is the checker. Java 21 is enough. The pinned jar is TLC 1.7.4.

Read `/statechart` and run it on `PointerModes.tla` with `PointerModes.cfg`, then once more with `OverviewIsDimmed.cfg`. The config files and the view module sit in this directory. `/statechart` reads the result. Do not copy its flags into this skill. They change between machines.

Why two runs: three rules fail on the current code. After a rule fails, `/statechart` drops it and reruns TLC with a cap of 100,000 distinct states. This model has 191,268, so the first run lists `OverviewIsDimmed` under "Rules not checked". `OverviewIsDimmed.cfg` names only that rule, so the second run checks every state.

If `mise` is not installed, set `TLA2TOOLS` to a `tla2tools.jar` of version 1.7.4 and `JAVA` to Java 11 or later. `/statechart` uses those variables.

Each action in `PointerModes.tla` names the function it stands for. One action is one step in that function. `onCursorButton` updates `server.pressed`, and clears `superTap` on a press, before it calls the mode. Nothing runs between those, so the press or release action includes them. Names match the code.

## What holds

- `ReleaseFollowsPress`: for each button, `PointerNotifyButton` press calls are at least its release calls.
- `KeyReleaseFollowsPress`: for Super and Escape, `KeyboardNotifyKey` press calls are at least its release calls.
- `DimOnlyInOverview`: the scrim is fading in or on only while the mode is the overview. The dim fading out after the overview closes is intended, and the model keeps that as its own state.
- `OverviewIsDimmed`: while the mode is the overview, the scrim is fading in or on.

The model starts after `init` has called `startNormal`. It has the following:

- One view: absent, floating, tiled, or hidden. It is an XDG toplevel or an Xwayland surface.
- Two buttons and two keys, Super and Escape.
- The eight input modes.
- The scrim: off, fading in, on, or fading out.
- `superTap`.
- Whether a New box waits for its program's window.

A button or key can have at most two press calls still unmatched. TLC checks a state past that bound, including a negative count, and does not expand it. The search inside the bound is 191,268 distinct states, depth 37.

What the model leaves out:

- Coordinates, `inView`, and `prevEdges`. `CursorMoved` writes those only to choose a cursor image.
- The overview's slots and hover, which are layout.
- Window tweens. `verify-window-animation` covers those.
- The logo key. A held logo key opens a menu the way the status bar does.
- Keys other than Super and Escape. Holding one only stops a Super tap.
- Keyboard focus changes. One client keeps the keyboard. A focus change sends a leave and then an enter that lists the held keys, so it can only rebalance a count, never unbalance it.

wlroots 0.20.2 ignores a button release when that button is not already in the seat's pressed list. That filter is outside this model. Leave it out. The rule is about the calls kawa makes.

A press that was delivered and a release that was not can make that seat drop the next press of the button. This rule allows a positive count. It does not check that case.

## What the last run found

`/statechart` reports three rules broken on `76f7ac7116c74caa75faaf36066b37143487d775`. `OverviewIsDimmed` holds on all 191,268 states.

### `ReleaseFollowsPress` fails, and that is not a bug

The shortest path has 2 steps:

0. Normal, no button held.
1. The left button goes down on empty space. Normal, left held.
2. The left button comes up and the release is delivered. Unmatched left release.

`onCursorButton` records the left press and calls `inputModeNormal.CursorButtonPressed`. The cursor is not on the status bar or a layer, `surfaceAt` finds no view, and the button is not right, so the function returns without `PointerNotifyButton`. The release calls `inputModeNormal.CursorButtonReleased`, which always calls `PointerNotifyButton` for the release.

The same rule fails in these other ways. Each press skips `PointerNotifyButton`:

- A right click on a window border. The move delivers the release.
- A left click on a floating border. The border resize delivers the release.
- A left click on a tiled border. Normal mode delivers the release.
- An overview press, then Escape, then the release in normal mode.

### `DimOnlyInOverview` fails, and that is a bug

The dim stays on after the overview is gone, until the next time the overview opens and closes. It was introduced in `9278071` (#35). Only `inputModeOverview.exit` calls `startOverviewScrim(0)`, and three other ways out of the overview change `server.inputMode` without it. `renderOverviewScrim` draws the scrim in every mode.

The shortest path has 3 steps:

0. Normal, no button held.
1. The right button goes down on the status bar and a menu opens. Menu open, right held.
2. The right button comes up on Overview. `startOverview` starts the scrim toward 1.
3. The X11 window sends a `_NET_WM_MOVERESIZE` move. The Xwayland `OnRequestMove` handler calls `startMove` with no button check. The mode is move, and the dim is still on.

A scratch copy without the Xwayland actions finds the XDG path:

- Menu open with right held, then left down.
- Right comes up on Overview, with left still held.
- The XDG window asks to move. `len(pressed) > 0`, so `startMove` runs.

A copy without the XDG actions too finds the New-box path:

- A New box starts its program while left is held.
- The overview opens.
- The program's window maps. `onMapView` sees `len(pressed) > 0` and calls `startBorderResizeFrom`.

A copy without all three holds on 93,816 states, so those three are the only ways. All three were reproduced live on kawa. The evidence is in `/workspace/kawa-anim-verify/evidence/scrim/`.

### `KeyReleaseFollowsPress` fails, and that is a bug

A focused client gets a key release with no press. It was introduced in `9278071` (#35). The overview is a `KeyPresser`, so `onKeyboardKeyPressed` hands it every press and never calls `KeyboardNotifyKey`. `onKeyboardKeyReleased` still sends every release to the seat, and wlroots passes it to the focused client.

The shortest path has 4 steps:

0. Normal, no button held.
1. The right button goes down on the status bar and a menu opens.
2. The right button comes up on Overview.
3. Super goes down, and the overview takes it.
4. Super comes up. The client gets a Super release, and the Super tap closes the overview.

Escape does the same: its press closes the overview, and its release goes to the client. A live replay with `WAYLAND_DEBUG=1` on a focused client showed `wl_keyboard.key` releases for keys 1 (Escape) and 125 (Super) with no presses. In normal mode, Escape gave a press and a release.

A failure you can walk through the Go, one action per step, is a bug in the code when a client can observe it. A failure you cannot walk is a mistake in the model. Fix the model. Do not weaken a rule so that a real failure disappears.

## Not a change to make

The `ReleaseFollowsPress` paths are not a bug to fix in kawa. In wlroots 0.20.2, `wlr_seat_pointer_notify_button` looks for the button in the seat's pressed list. If the release is not there, the function returns 0 before the pointer grab sends anything (`types/seat/wlr_seat_pointer.c`, the `if (!found) return 0` branch). The client does not see the release, and the seat's count stays zero.

`inputModeNormal.CursorButtonReleased`, `inputModeMove.CursorButtonReleased`, and the border-resize release all call `PointerNotifyButton` for the release. The move comment says the client got the press that started a move it asked for, and the seat will not send that button again until the release arrives. Deleting those calls would stick a button whose press was delivered. Leave `ReleaseFollowsPress` as written.

## Prove a break, then put it back

Run each of these on a scratch copy of the model and config outside the repo. Leave the rule as written, and do not commit the scratch.

- **Overview release.** The overview's own release delivers nothing. The failing `ReleaseFollowsPress` hides a break there, because the bad state is one the empty left click already reaches. To see it:
  1. Append `OverviewDeliversNothing == [][(mode = "overview") => delivered' = delivered]_vars` to the model, and name it with `PROPERTY` in the config.
  2. Check that it holds on all 191,268 states.
  3. In `OverviewRelease`, deliver the release: `Minus(b)` in place of `delivered`.
  4. Rerun. It fails in four steps: status-bar menu, a left press, right up on Overview, then the left release, delivered with no press.
- **Dim on exit.** Remove the `XdgRequestMove`, `XdgRequestResize`, `XwaylandRequestMove`, `XwaylandRequestResize`, and `MapNewView` lines from `Next`, and check `DimOnlyInOverview` alone. It holds on 93,816 states. Then make `ExitMode` keep `dim` in place of `"out"`, as if `exit` lost `startOverviewScrim(0)`. Rerun. It fails in three steps: the menu opens, Overview, then Escape.
- **Dim on entry.** Make `OverviewMode` keep `dim` in place of `"in"`, as if `startOverview` lost `startOverviewScrim(1)`. Rerun with `OverviewIsDimmed.cfg`. It fails in two steps: the menu opens, then the release on Overview.
- **Keys.** In `KeyPress`, make the overview branch deliver the press: `keyDelivered` plus one, in place of `keyDelivered`. `KeyReleaseFollowsPress` then holds on 87,624 states. The overview swallowing the press is the whole failure.

## After the code changes

Update the action that names the step you changed, from the code, before you rerun. Then move the sync commit below forward only if the model still describes the code and you have rerun `/statechart`.

When the code moved and this skill was not used, use `/maintain-formal-verification-skill`.

## Coverage

| Code | Model action |
| --- | --- |
| `onCursorButton` press, normal mode, status bar | `NormalPressStatusBar` |
| `onCursorButton` press, normal mode, layer | `NormalPressLayer` |
| `onCursorButton` press, normal mode, no view | `NormalPressEmpty` |
| `onCursorButton` press, normal mode, view surface | `NormalPressSurface` |
| `onCursorButton` press, normal mode, view border | `NormalPressBorder` |
| `inputModeNormal.CursorButtonReleased` | `NormalRelease` |
| `onCursorButton` press during move | `MovePress` |
| `inputModeMove.CursorButtonReleased` | `MoveRelease` |
| `onCursorButton` press during border resize | `BorderPress` |
| `inputModeBorderResize.CursorButtonReleased` | `BorderRelease` |
| `onCursorButton` press during a menu | `MenuPress` |
| `inputModeMenu.CursorButtonReleased` and `Menu.Select` | `MenuRelease` |
| `inputModeSelectView.CursorButtonPressed` | `SelectPress` |
| `onCursorButton` release during select | `SelectRelease` |
| `inputModeResize.CursorButtonPressed` | `ResizePress` |
| `inputModeResize.CursorButtonReleased` | `ResizeRelease` |
| `inputModeNew.CursorButtonPressed` | `NewPress` |
| `inputModeNew.CursorButtonReleased` | `NewRelease` |
| `inputModeResize.CursorMoved` then `startBorderResizeFrom` | `ResizeDrag` |
| `inputModeNew.CursorMoved` | `NewDrag` |
| `onDestroyView` | `DestroyView` |
| `onCursorButton` press during the overview | `OverviewPress` |
| `inputModeOverview.CursorButtonReleased` then `exit` | `OverviewRelease` |
| XDG `OnRequestMove` and `OnRequestResize` | `XdgRequestMove`, `XdgRequestResize` |
| Xwayland `OnRequestMove` and `OnRequestResize` | `XwaylandRequestMove`, `XwaylandRequestResize` |
| `onMapView`, the `newViews` arm, `startBorderResizeFrom` or `focusView` | `MapNewView` |
| `onMapView` with no box | `MapView` |
| `onExited` | `ProgramExits` |
| `onCursorAxis` | `CursorAxis` |
| `onKeyboardKeyPressed`, `inputModeOverview.KeyPressed`, `KeyboardNotifyKey` | `KeyPress` |
| `onKeyboardKeyReleased`, `inputModeNormal.SuperTapped`, `inputModeOverview.SuperTapped` | `KeyRelease` |
| `startOverview`, `startOverviewScrim(1)` | inside `KeyRelease` and `MenuRelease` |
| `inputModeOverview.exit`, `startOverviewScrim(0)` | inside `OverviewRelease`, `KeyPress`, `KeyRelease` |
| `onFrame` once the scrim tween is done | `ScrimTweenDone` |

`MenuRelease` runs `onMainMenuNew`, `onMainMenuResize`, `onMainMenuTile`, `onMainMenuMove`, `onMainMenuClose`, `onMainMenuOverview`, `onMainMenuHide`, and `onSystemMenuLogOut`. `SelectPress` runs the callback those resize, tile, move, close, and hide items stored. `onSystemMenuLogOut` ends the session. `onMainMenuClose` asks the view to close and does not destroy it in that step.

Sync commit: `d1979ed06e4e36af1f12eddd5b3ebadd8a3b6f26`

That commit is the model and this skill, confirmed against `master` at `76f7ac7116c74caa75faaf36066b37143487d775`. The commit that only records this SHA does not change the model. Do not move the sync commit to it.
