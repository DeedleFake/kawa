---
name: verify-new-window
description: "Check kawa's New box against the exit pipe and the map that consumes it. Use when a change touches exec, onExited, the exit pipe, onMapView, resizeNewView, or inputModeNew."
---

# Verify the new window box

Each pid's box is consumed by at most one map, an exit dequeued on the event loop drops that box if map has not consumed it, and one drag calls exec at most once.

One drag opens two windows in the box, or a box is applied again after the program has exited.

## When a change touches this

Read the diff for any of these:

- `exec` and `onExited` in `internal/kawa/server.go`
- `loopPipe` in `internal/kawa/pipe.go`
- `onMapView`, `resizeNewView`, and `addView` in `internal/kawa/view.go`, plus the XDG initial commit that calls `resizeNewView`
- `inputModeNew` and `startNew` in `internal/kawa/mode.go`
- `onCursorButton` in `internal/kawa/input.go`, which updates `pressed` before the mode runs

A change that only renames a local, or that only edits how a normal window is centered, does not touch this check. Anything that reorders the store, the pipe write, the delete, or the `started` flag does.

## The check

The question is whether the drag, the wait goroutine, and the event loop can apply one box twice or start two programs from one drag. That is a model-checking question. The model is TLA+. TLC is the checker. Java 21 is enough. The pinned jar is TLC 1.7.4.

Read `/statechart` and run it on `NewWindow.tla`. The config file and the view module sit in this directory. `/statechart` reads the result. Do not copy its flags into this skill. They change between machines.

If `mise` is not installed, set `TLA2TOOLS` to a `tla2tools.jar` of version 1.7.4 and `JAVA` to Java 11 or later. `/statechart` uses those variables.

Each action in `NewWindow.tla` names the function it stands for. One action is one step in that function. Names match the code.

## What holds

`NewWindowBox` is the promise above. One drag stores at most one box. Each pid is applied by at most one map. After `onExited` has dequeued a pid, that box is absent, and a later map does not apply it.

The model starts after `startNew` has installed `inputModeNew` and `init` has created the exit pipe. It has one drag, two large pointer moves, two `resizeNewView` reads, and two map attempts for the first program. The pipe is a queue of pids. The comment in `onExited` says a 4-byte write is atomic. This check assumes a read delivers whole pids. The waiter only appends to the queue. Only the event loop deletes or applies a box.

`exec` stores a pointer at the drag rect. The box is `shared` with that rect until the mode is replaced, then `frozen`. A later move updates the rect only while the box is shared. `resizeNewView` reads the box and does not delete it. `onMapView` deletes it. While a button is still down, map also calls `startBorderResizeFrom`, which replaces the mode.

An exit that the event loop dequeues before map, so the window is placed like any other, is the path the comment in `onExited` describes. It is not a failure.

A term that fails to start is left out. It stores nothing, and `started` is still set when `exec` returns. Also left out: a second drag from the menu, a button other than the right button (it calls `startNormal` and does not call `exec`), a second right press (it resets the rect and does not call `exec`), shutdown closing the pipe, and a child whose pid was never stored. Pids are not reused. The event loop does not run `onExited` or `onMapView` until `exec` and `CursorMoved` have returned, so the store is visible before any dequeue of that pid.

## What the last run found

Nothing. TLC searched the whole graph. 205 distinct states, depth 12. The rule holds. There is no bug to fix in this system.

The chart view collapses steps that stay inside one label. A nudge that is still under `MinWidth` or `MinHeight`, a second large move after `started` is set, a `resizeNewView` read, and a second map that finds the box already gone are among those collapsed steps. The collapsed steps are still in the 205 states.

## Prove a break, then put it back

This check was seen to fail. To see it again:

1. In `CursorMoved` of `inputModeNew`, delete `m.started = true` so a later large move calls `exec` again.
2. In `MoveLarge`, do not set `started`. That is the same change in the model. Do not change the invariant.
3. Read `/statechart` on the spec.

The shortest failure is: the right button starts the drag, the first large move stores a box, the second large move stores another box. Restore both files. The rule holds again, on the same 205 states.

A failure you can walk through the Go functions, one action per step, is a bug in the code. A failure you cannot walk is a mistake in the model. Fix the model. Do not weaken `NewWindowBox` so a real failure disappears.

## After the code changes

Update the action that names the step you changed, from the code, before you rerun. Then move the sync commit below forward only if the model still describes the code and you have rerun `/statechart`.

When the code moved and this skill was not used, use `/maintain-formal-verification-skill`.

## Coverage

| Code | Model action |
| --- | --- |
| `onCursorButton` press, then `CursorButtonPressed` | `PressRight` |
| `CursorMoved` under `MinWidth` or `MinHeight` | `Nudge` |
| `CursorMoved` once the rect is large enough, and `exec` | `MoveLarge` |
| `onCursorButton` release, then `CursorButtonReleased` | `Release` |
| goroutine `Wait` then `Write` inside `exec` | `ProcessExits` |
| `onExited` | `OnExited` |
| `resizeNewView` from `addView` and the XDG initial commit | `ResizeRead` |
| `onMapView` | `Map` |

Sync commit: `00cefb0f4af37ddb1de5fa4ec849d6e61ac9e2b4`

That commit is the model and this skill, confirmed against `master` at `183c57a28dd95391af3ad5f4910cd6a06929b14f`. The commit that only records this SHA does not change the model. Do not move the sync commit to it.
