---
name: verify-pointer-modes
description: "Check that kawa delivers a pointer button release only after that button's press. Use when a change touches input modes, onCursorButton, a menu pointer callback, or an XDG move or resize request."
---

# Verify pointer modes

A button release is delivered to the seat only after that button's press was delivered, and the seat's delivered count for that button never goes negative.

An unmatched release call does not reach a client. wlroots 0.20.2 returns before sending a release for a button that is not already in the seat's pressed list.

## When a change touches this

Read the diff for any of these:

- `onCursorButton` in `internal/kawa/input.go`
- the input modes and `startNormal`, `startMenu`, `startMove`, `startBorderResize`, `startBorderResizeFrom`, `startSelectView`, `startResize`, `startNew`, and `startOverview` in `internal/kawa/mode.go`
- `CursorButtonPressed` and `CursorButtonReleased` on those modes
- the main menu and system menu callbacks in `internal/kawa/server.go`
- `inputModeOverview` in `internal/kawa/overview.go`, and `onKeyboardKeyPressed` and `onKeyboardKeyReleased` in `internal/kawa/input.go`, which choose the mode that a Super tap or Escape reaches
- `onDestroyView`, and the XDG `OnRequestMove` and `OnRequestResize` handlers in `internal/kawa/view.go`

A change that only renames a cursor image, or that edits keyboard shortcuts, does not touch this check. Anything that adds or removes a `PointerNotifyButton` call, or that changes which mode is active when a button comes up, does.

## The check

The question is whether a release call can reach the seat without a press call for that button. That is a model-checking question. The model is TLA+. TLC is the checker. Java 21 is enough. The pinned jar is TLC 1.7.4.

Read `/statechart` and run it on `PointerModes.tla`. The config file and the view module sit in this directory. `/statechart` reads the result. Do not copy its flags into this skill. They change between machines.

If `mise` is not installed, set `TLA2TOOLS` to a `tla2tools.jar` of version 1.7.4 and `JAVA` to Java 11 or later. `/statechart` uses those variables.

Each action in `PointerModes.tla` names the function it stands for. One action is one step in that function. `onCursorButton` updates `server.pressed` before it calls the mode, and nothing runs between those two, so the press or release action includes both. Names match the code.

## What holds

`ReleaseFollowsPress` says that for the left button and the right button, the number of `PointerNotifyButton` press calls is at least the number of release calls.

The model starts after `init` has called `startNormal`. It has one view (absent, floating, tiled, or hidden), two buttons, and the eight input modes. A button can have at most two press calls still unmatched. TLC checks a state past that bound, including a negative count, and does not expand it. The search inside the bound is 1341 distinct states, depth 23. `ReleaseFollowsPress` fails inside that search, so run TLC with `-continue` to count it, or read `/statechart`, which stops at the first failure.

The model leaves out coordinates, which key it is except Escape and a lone Super tap, the overview's slot layout, hover, and animation, the logo key, Xwayland move and resize requests, `inView`, and `prevEdges`. `CursorMoved` on the normal mode writes `inView` and `prevEdges` only to choose a cursor image. It does not call `PointerNotifyButton`. A held logo key opens a menu the way the status bar does. Xwayland's move and resize handlers do not check `len(pressed)`. The XDG handlers do, and the model includes that gate.

wlroots 0.20.2 ignores a release call when that button is not already in the seat's pressed list. The library then does not send the release to a client, and its own count stays at zero. That filter is outside this model. Leave it out. The rule is about the calls kawa makes.

A press that was delivered and a release that was not can make that seat drop the next press of the button. This rule allows a positive count. It does not check that case.

## What the last run found

`ReleaseFollowsPress` fails. The shortest path has 2 steps:

0. Normal, no button held.
1. The left button goes down on empty space. Normal, left held.
2. The left button comes up and the release is delivered. Unmatched left release.

`init` has called `startNormal`, and no view is mapped. `onCursorButton` records the left press and calls `inputModeNormal.CursorButtonPressed`. The cursor is not on the status bar or a layer, `surfaceAt` finds no view, and the button is not right, so the function returns without `PointerNotifyButton`. The release calls `inputModeNormal.CursorButtonReleased`, which always calls `PointerNotifyButton` for the release.

The overview adds one more way to the same state. Open the overview with a Super tap or the Overview menu item, press a button, press Escape, and release the button. The overview has no press handler, so the press is not delivered. Escape leaves the button held, `inputModeNormal.CursorButtonReleased` delivers the release, and the left count is -1. A release inside the overview does not do this. `inputModeOverview.CursorButtonReleased` leaves through `exit` and delivers nothing, and the model checks that the overview's own steps never change the delivered counts.

The same rule fails for a right click on a window border (the move delivers the release), a left click on a floating border (the border resize delivers the release), and a left click on a tiled border (normal mode delivers the release). Each of those presses skips `PointerNotifyButton`.

The picture from `/statechart` is this shortest path. The whole search is 1341 states, which is past the point where the picture shows every state.

## Not a change to make

These paths are not a bug to fix in kawa. In wlroots 0.20.2, `wlr_seat_pointer_notify_button` looks for the button in the seat's pressed list. If the release is not there, the function returns 0 before the pointer grab sends anything (`types/seat/wlr_seat_pointer.c`, the `if (!found) return 0` branch). The client does not see the release, and the seat's count stays zero. The next press of that button is sent as usual.

`inputModeNormal.CursorButtonReleased`, `inputModeMove.CursorButtonReleased`, and the border-resize release all call `PointerNotifyButton` for the release. The move comment says the client got the press that started a move it asked for, and the seat will not send that button again until the release arrives. Deleting those calls would stick a button whose press was delivered.

Leave `ReleaseFollowsPress` as written. It records the calls kawa makes. Do not delete a release call to make the rule pass.

A failure you can walk through the Go, and that a client can observe, is a bug in the code. A failure you cannot walk is a mistake in the model. This failure walks, and the client cannot observe it.

## Prove a break, then put it back

This check was seen to fail on the code above. To see it catch a break you add:

1. In `inputModeResize.CursorButtonReleased`, call `PointerNotifyButton` for the release before `startNormal`.
2. In `ResizeRelease`, deliver that release. That is `Minus(b)` where the action currently leaves `delivered` unchanged. Do not change the invariant.
3. Read `/statechart` on the spec.

The shortest path stays the empty left click, because that break is still there. The resize edit is a second break. Right click the status bar, release on Resize, right click a window, release before the box starts, right click to start the box, and release. The last release is delivered with no press call. Restore both files. The empty left click is the shortest path again, and the search inside the bound is 1341 states again.

The overview steps get a second break, because the shortest path above hides it. A release that the overview delivers lands in a state the empty left click already reaches, so the failing rule alone does not show it. Use a temporary action property instead:

1. In `inputModeOverview.CursorButtonReleased`, call `PointerNotifyButton` for the release before `exit`.
2. In `OverviewRelease`, use `Minus(b)` in place of `delivered` in both `ToNormal` calls.
3. Append `OverviewDeliversNothing == [][(mode = "overview") => delivered' = delivered]_vars` to the model and name it with `PROPERTY` in a scratch copy of the config. Run TLC on that scratch directory. Do not commit it.

The property holds on the real model, 1341 states. With the break it fails in three steps: a Super tap opens the overview, the left button goes down, the left button comes up, and the release is delivered with no press call. Restore the model. The property is not kept in `PointerModes.tla`.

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
| XDG `OnRequestMove` | `XdgRequestMove` |
| XDG `OnRequestResize` | `XdgRequestResize` |
| `onDestroyView` | `DestroyView` |
| `inputModeNormal.SuperTapped` then `startOverview` | `NormalSuperTap` |
| `onCursorButton` press during the overview | `OverviewPress` |
| `inputModeOverview.CursorButtonReleased` then `exit` | `OverviewRelease` |
| `inputModeOverview.KeyPressed` on Escape then `exit` | `OverviewEscape` |
| `inputModeOverview.SuperTapped` then `exit` | `OverviewSuperTap` |

`MenuRelease` runs `onMainMenuNew`, `onMainMenuResize`, `onMainMenuTile`, `onMainMenuMove`, `onMainMenuClose`, `onMainMenuOverview`, `onMainMenuHide`, and `onSystemMenuLogOut`. `SelectPress` runs the callback those resize, tile, move, close, and hide items stored. `onSystemMenuLogOut` ends the session. `onMainMenuClose` asks the view to close and does not destroy it in that step.

Sync commit: `d1979ed06e4e36af1f12eddd5b3ebadd8a3b6f26`

That commit is the model and this skill, confirmed against `master` at `76f7ac7116c74caa75faaf36066b37143487d775`. The commit that only records this SHA does not change the model. Do not move the sync commit to it.
