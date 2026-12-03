---
name: verify-layer-shell
description: "Check kawa's layer-shell list membership and keyboard handoff. Use when a change touches onNewLayerSurface, onLayerSurfaceCommit, onDestroyLayerSurface, removeLayerSurface, exclusiveLayer, focusLayer, updateLayerFocus, or restoreFocus."
---

# Verify layer shell keyboard

The surface is in at most one layer list. While it has the keyboard, it is mapped, its interactivity is not none, and if that interactivity is exclusive then its layer is overlay or top. When that stops being true, focus returns to the previous view if that view is still floating or tiled, else to the top floating view, else to the top tiled view, else to nothing.

A panel keeps the keyboard after it moves to the background layer, unmaps, or is destroyed, and the window underneath never gets it back.

## When a change touches this

Read the diff for any of these in `internal/kawa/layers.go`:

- `onNewLayerSurface`
- the map listener and the unmap listener registered there
- `onLayerSurfaceCommit`
- `onDestroyLayerSurface`
- `removeLayerSurface`
- `exclusiveLayer`
- `focusLayer`
- `updateLayerFocus`
- `restoreFocus`

A change that only edits anchor placement in `arrangeLayers` does not touch this check. Anything that reorders a layer list, or that changes when `updateLayerFocus` runs, does.

## The check

The question is whether map, unmap, commit, and destroy can leave the keyboard on a layer surface that should not have it. That is a model-checking question. The model is TLA+. TLC is the checker. Java 21 is enough. The pinned jar is TLC 1.7.4.

Read `/statechart` and run it on `LayerShell.tla`. The config file and the view module sit in this directory. `/statechart` reads the result. Do not copy its flags into this skill. They change between machines.

If `mise` is not installed, set `TLA2TOOLS` to a `tla2tools.jar` of version 1.7.4 and `JAVA` to Java 11 or later. `/statechart` uses those variables.

Each action in `LayerShell.tla` names the function it stands for. One action is one step in that function. Names match the code.

## What holds

`LayerFocusReturns` says the surface is in at most one layer list, and the keyboard is either on an eligible layer surface or on the view `restoreFocus` would pick.

The model has one output, one layer surface, and one ordinary view. The view stays in the floating list, and the tiled list stays empty, so `restoreFocus` picks that view. It leaves out anchor geometry, popups, clicks, and a second layer surface.

`Map`, `Unmap`, `Commit`, and `Destroy` are separate actions, because the Go handlers do not order unmap before destroy. `updateLayerFocus` runs inside `Map`, inside `Unmap`, and inside `Commit` when the layer changes or the keyboard-interactivity bit is set. `onDestroyLayerSurface` does not call it. The keep check allows on-demand on any layer, and exclusive only on overlay or top.

## What the last run found

Nothing. TLC searched the whole graph. 49 distinct states. `LayerFocusReturns` holds.

Before the fix, a mapped exclusive panel kept the keyboard after a commit moved it to the background. `onLayerSurfaceCommit` now calls `updateLayerFocus` when the layer changes. `layerMayKeepKeyboard` keeps an exclusive keyboard only on the top and overlay layers, and keeps an on-demand keyboard on any layer.

## Prove a break, then put it back

This check was seen to fail on a second edit as well. To see that one:

1. In `onNewLayerSurface`, change the map listener so it calls `focusLayer` and does not call `updateLayerFocus`.
2. In `Map`, give the layer the keyboard directly. That is the same change in the model. Do not change the invariant.
3. Read `/statechart` on the spec.

The shortest failure is: a panel is created on the background layer, the initial commit leaves interactivity at none, the panel is mapped and takes the keyboard. It is mapped, its interactivity is none, and it has the keyboard. Restore both files. The rule holds again, on the same 49 states.

A failure you can walk through the Go functions, one action per step, is a bug in the code. A failure you cannot walk is a mistake in the model. Fix the model. Do not weaken `LayerFocusReturns` so a real failure disappears. Do not change the Go to make this check pass unless the user asks.

## Assumptions

- One output exists, so `onNewLayerSurface` inserts the surface instead of destroying it.
- The one view stays floating. A closed view, a tiled view, and a second window are outside this model. The formula in `restoreFocus` is the one in the code. With this bound it picks the view.
- wlroots 0.20.2 runs the surface unmap listener before the layer-surface destroy listener. `Destroy` is taken only while the surface is unmapped, which is when `onDestroyLayerSurface` is entered. The handler itself does not check `Mapped` and does not restore focus. The keyboard result for destroy depends on this order. The background-layer failure does not.
- `Map` is taken only after a commit. The first commit has no buffer. wlroots rejects a buffer until the surface has been configured, and kawa configures it from that first commit.
- Keyboard interactivity changes only on a commit that sets the keyboard bit. A layer change is a separate bit.
- A null buffer commit unmaps the surface and resets `initialized`, so `onLayerSurfaceCommit` returns before it moves the list. The model does not give that commit a separate early return. Unmap already ran, and the layer change that strands the keyboard is a commit that keeps the buffer.

## After the code changes

Update the action that names the step you changed, from the code, before you rerun. Then move the sync commit below forward only if the model still describes the code and you have rerun `/statechart`.

When the code moved and this skill was not used, use `/maintain-formal-verification-skill`.

## Coverage

| Code | Model action |
| --- | --- |
| `onNewLayerSurface` | `New` |
| surface `OnMap` listener | `Map` |
| surface `OnUnmap` listener | `Unmap` |
| `onLayerSurfaceCommit` | `Commit` |
| `onDestroyLayerSurface` | `Destroy` |
| `removeLayerSurface` | list update inside `Commit` and `Destroy` |
| `exclusiveLayer`, `focusLayer`, `updateLayerFocus`, `restoreFocus` | focus update inside `Map`, `Unmap`, and `Commit` when the keyboard bit is set |

Sync commit: `8425cef8573d3a764b57305d9af0c870eee3800f`

That commit is the model and this skill after the layer-focus fix, confirmed against `master` at `76f7ac7116c74caa75faaf36066b37143487d775`. The commit that only records this SHA does not change the model. Do not move the sync commit to it.
