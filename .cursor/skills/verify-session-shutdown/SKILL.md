---
name: verify-session-shutdown
description: "Check kawa's cancel-versus-teardown race. Use when a change touches Server.Run, teardown, onCanceled, loopPipe.close, or the logout path that calls shutdown."
---

# Verify session shutdown

The cancel callback finishes writing its byte before teardown closes the pipe, or the wait stops the callback so the write never starts. A close that races the write hits a closed file descriptor and the event loop can miss the cancel.

## When a change touches this

Read the diff for any of these:

- `Run`, `teardown`, `onCanceled`, and `release` in `internal/kawa/kawa.go`
- `close` in `internal/kawa/pipe.go`
- `shutdown` in `internal/kawa/server.go`, including `onSystemMenuLogOut`

A change that only renames a local, or that edits Xwayland startup, does not touch this check. Anything that reorders the wait, the write, or the pipe close does.

## The check

The question is whether two actors, the cancel callback and the event loop, can order the write and the close badly. That is a model-checking question. The model is TLA+. TLC is the checker. Java 21 is enough. The pinned jar is TLC 1.7.4.

Read `/statechart` and run it on `SessionShutdown.tla`. The config file and the view module sit in this directory. `/statechart` reads the result. Do not copy its flags into this skill. They change between machines.

If `mise` is not installed, set `TLA2TOOLS` to a `tla2tools.jar` of version 1.7.4 and `JAVA` to Java 11 or later. `/statechart` uses those variables.

Each action in `SessionShutdown.tla` names the function it stands for. One action is one step in that function. Names match the code.

## What holds

`CancelWriteFinishesBeforeClose` says the pipe is closed only when the callback is `finished` or `stopped`.

The model starts after `init` has created the pipe and `Run` has registered `AfterFunc`. It has one callback, one pipe, and one loop. It leaves out Xwayland destruction, `DestroyClients`, the OS-thread lock, and a failed `init`. Those steps sit around this race and do not decide it.

## What the last run found

Nothing. TLC searched the whole graph. 21 distinct states, depth 8. The rule holds. There is no bug to fix in this system.

The chart view collapses steps that stay inside one label, such as the context becoming done while `Run` has only started. The collapsed steps are still in the 21 states.

## Prove a break, then put it back

This check was seen to fail. To see it again:

1. In `Run`, change the defer so it calls `stopCancel` and does not receive on `wrote`.
2. In `WaitForCallback`, allow `waited` to become true while `callback` is still `running`. That is the same change in the model. Do not change the invariant.
3. Read `/statechart` on the spec.

The shortest failure is: the context is canceled, the callback starts, the event loop starts, the user logs out, the defer does not wait, teardown closes the pipe. The callback is still `running`. Restore both files. The rule holds again, on the same 21 states.

A failure you can walk through the Go functions, one action per step, is a bug in the code. A failure you cannot walk is a mistake in the model. Fix the model. Do not weaken `CancelWriteFinishesBeforeClose` so a real failure disappears.

## After the code changes

Update the action that names the step you changed, from the code, before you rerun. Then move the sync commit below forward only if the model still describes the code and you have rerun `/statechart`.

When the code moved and this skill was not used, use `/maintain-formal-verification-skill`.

## Coverage

| Code | Model action |
| --- | --- |
| `Run` context done | `ContextCancels` |
| `AfterFunc` callback start | `CallbackStarts` |
| callback `Write` then `close(wrote)` | `CallbackWrites` |
| `display.Run` | `EventLoopStarts` |
| `onCanceled` then `shutdown` | `CancelEndsLoop` |
| `onSystemMenuLogOut` | `UserLogsOut` |
| wait defer in `Run` | `WaitForCallback` |
| `teardown` to `release` to `loopPipe.close` | `ClosePipe` |

Sync commit: `de58c7d8f8223943d3dff5c67e8cfbffcb45c1ae`

That commit is the model and this skill, confirmed against `master` at `183c57a28dd95391af3ad5f4910cd6a06929b14f`. The commit that only records this SHA does not change the model. Do not move the sync commit to it.
