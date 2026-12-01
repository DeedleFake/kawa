---
name: verify-xdg-configure
description: "Check kawa's XDG toplevel size serial handshake. Use when a change touches viewSurfaceXDG.Resize, caughtUp, onCommit, or the initial commit in addXDGToplevel."
---

# Verify the XDG size configure handshake

While the client has not acked the last size configure, a newer size is stored and not sent, the stored size is sent once after the ack, a resize before the surface is initialized sends nothing, and the initial commit clears the outstanding serial and the pending flag so the first configure is not blocked by a stale serial.

The window sticks at the old size, or the client is sent a second size before it acked the first.

## When a change touches this

Read the diff for any of these:

- `Resize`, `caughtUp`, and `onCommit` in `internal/kawa/surface.go`
- the `OnCommit` handler inside `addXDGToplevel` in `internal/kawa/view.go`

A change that only renames a local does not touch this check. `onNewToplevelDecoration` does not touch it either. Its `setMode` is a one-shot decoration configure, and this handshake leaves that path out. Anything that reorders the caught up test, the pending store, the `SetSize` call, or the initial commit clear does touch this check.

Presentation bounds tweens are out of model scope. Logical `Resize` call sites and serial handshake steps must still match the named actions.

## The check

The question is whether a resize, an ack, and the initial commit can order the size serial badly. That is a model checking question. The model is TLA+. TLC is the checker. Java 21 is enough. The pinned jar is TLC 1.7.4.

Read `/statechart` and run it on `XdgConfigure.tla`. The config file and the view module sit in this directory. `/statechart` reads the result. Do not copy its flags into this skill. They change between machines.

If `mise` is not installed, set `TLA2TOOLS` to a `tla2tools.jar` of version 1.7.4 and `JAVA` to Java 11 or later. `/statechart` uses those variables.

Each action in `XdgConfigure.tla` names the function it stands for. One action is one step in that function. Names match the code. `caughtUp` is the test inside `Resize` and `onCommit`. It is not its own action.

## What holds

`SizeConfigureHandshake` is the handshake. At most one size configure is waiting for an ack. A resize sends nothing while the surface is not initialized, and an unmap drops the live configure. After initialization a size has been sent for this life, so a stale serial did not block the first configure. The size last requested is the size last sent, except while a newer size is stored and the client has not caught up. After the ack commit, that stored size is not still pending.

The model has one toplevel, the sizes 1 and 2, and serials 1 through 4. It starts when the toplevel exists and the surface is not initialized. `addView` may already have called `Resize` through `resizeNewView`. That call sends nothing. A fifth size configure is outside the bound, and the send actions stop there.

`SetSize` returns the next display serial. Inside this bound that serial is fresh, it is not 0, and the client has not already acked it. `wl_display_next_serial` returns 0 only after a uint32 wrap, and the `int32` reading of a uint32 subtraction flips at a forward gap of 2^31. Neither distance fits in serials 1 through 4, so both wraps are out of scope. Serials burned by other clients are out of scope for the same reason. Nothing else in the model schedules a configure, so `SetSize` is not given a serial that an earlier idle already owns.

`caughtUp` is true when `sizeSerial` is 0. Otherwise it is `int32` of the uint32 subtraction of `ConfigureSerial()` and `sizeSerial`, and that value is at least 0. For serials in 0 through 4 this is the same as the client serial being greater than or equal to `sizeSerial`. The model uses that comparison.

`UnmapCommit` is the null buffer commit. wlroots sets `Initialized` false and drops the configure list before the handler runs. `InitialCommit` is false on that commit, so the handler calls `onCommit`, and `Resize` sends nothing because the surface is not initialized. The next commit is initial again. The model keeps the client's last configure serial across the unmap, because that reset does not clear it. The ack may ride on the unmap commit, or it may not.

`Resize(0, 0)` uses the same send path as any other size. The model uses sizes 1 and 2 for that path and does not give 0 its own value. `resizeNewView` and `Resize(0, 0)` on the initial commit are one send. By the time that handler runs, `Initialized` is already true. wlroots sets it in the role commit, before the surface commit signal.

The model leaves out Xwayland, popups, decoration `setMode`, and `SetActivated`, `SetMaximized`, and `SetResizing`.

## What the last run found

Nothing. TLC searched the whole graph. 221 distinct states, depth 10. The rule holds. There is no bug to fix in this system.

The chart has 5 states and 9 arrows. It collapses the two sizes onto one arrow. It omits 185 steps that stay inside one label. Those steps are a resize dropped before the surface is ready, including after an unmap, and a resize that only replaces a size already stored. The omitted steps are still in the 221 states. The dropped resize sends nothing.

## Prove a break, then put it back

This check was seen to fail. To see it again:

1. In `Resize`, delete the `caughtUp` branch so an initialized surface always calls `SetSize` and clears `hasPending`.
2. In `Resize` in the model, delete the store branch and the `CaughtUp` guard on the send, so an initialized surface always schedules a size. That is the same change. Do not change the invariant.
3. Read `/statechart` on the spec.

The shortest failure is: the surface is not initialized, the initial commit sends a size, then `Resize` sends a second size before the client acks. Restore both files. The rule holds again, on the same 221 states.

A failure you can walk through the Go functions, one action per step, is a bug in the code. A failure you cannot walk is a mistake in the model. Fix the model. Do not weaken `SizeConfigureHandshake` so a real failure disappears.

## After the code changes

Update the action that names the step you changed, from the code, before you rerun. Then move the sync commit below forward only if the model still describes the code and you have rerun `/statechart`.

When the code moved and this skill was not used, use `/maintain-formal-verification-skill`.

## Coverage

| Code | Model action |
| --- | --- |
| `viewSurfaceXDG.Resize` | `Resize` |
| `addXDGToplevel` OnCommit, initial branch, including the clear and the `Resize` it calls | `InitialCommit` |
| `addXDGToplevel` OnCommit calling `onCommit` | `LaterCommit` |
| `addXDGToplevel` OnCommit on a null buffer commit, after wlroots has reset the surface | `UnmapCommit` |
| `caughtUp` | the `CaughtUp` test used by `Resize`, `LaterCommit`, and the invariant |

Sync commit: `37f8142eaead75ccd5ae68f00645d0489431b72e`

That commit is the model and this skill, confirmed against `master` at `183c57a28dd95391af3ad5f4910cd6a06929b14f`. The commit that only records this SHA does not change the model. Do not move the sync commit to it.
