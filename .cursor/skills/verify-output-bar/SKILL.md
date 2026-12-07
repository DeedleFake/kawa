---
name: verify-output-bar
description: "Check which live output kawa's status bar is attached to, and that a destroyed output keeps no layer surface. Use when a change touches onNewOutput, onDestroyOutput, addOutput, closeLayerSurfaces, or StatusBar Output and SetOutput."
---

# Verify output bar

The status bar's output is nil when no output is live and a member of the output list when one is, the first output gets the bar, destroying the bar's output moves the bar to a remaining output or to nil when none remain, and a destroyed output has no layer surface left on it.

The bar draws against a destroyed output, or a panel survives on an output that is gone.

## When a change touches this

Read the diff for any of these:

- `onNewOutput`, `onDestroyOutput`, and `addOutput` in `internal/kawa/output.go`
- `closeLayerSurfaces` in `internal/kawa/layers.go`
- `Output` and `SetOutput` in `internal/kawa/statusbar.go`

A change that only edits the title texture, the bar height, or where the bar is drawn does not touch this check. Anything that reorders the output list, the bar assignment, or the layer close does.

## The check

The question is whether the bar can point at an output that is gone, or a layer surface can stay on one. That is a model checking question. The model is TLA+. TLC is the checker. Java 21 is enough. The pinned jar is TLC 1.7.4.

Read `/statechart` and run it on `OutputBar.tla`. The config file and the view module sit in this directory. `/statechart` reads the result. Do not copy its flags into this skill. They change between machines.

If `mise` is not installed, set `TLA2TOOLS` to a `tla2tools.jar` of version 1.7.4 and `JAVA` to Java 11 or later. `/statechart` uses those variables.

Each action in `OutputBar.tla` names the function it stands for. One action is one step in that function. Names match the code.

## What holds

`OutputBarAttached` says the bar's output is nil when no output is live and a member of the live list otherwise, and an output outside that list has no layer surface.

The model starts with no outputs and no status bar, which is `Server` before the first `onNewOutput`. It has two output slots and one layer surface on an output. A slot used again after destroy stands for a later output, and that output starts with an empty layer list. With two slots, destroying the bar's output leaves at most one survivor, which is the `outputs[0]` the code picks.

`onNewOutput`, including `addOutput` and the status bar switch, is one step. Output `OnDestroy` runs only after that function has returned. Nothing in `onNewOutput` calls `onDestroyOutput`. The calls it makes in this repo, `InitRender`, `addOutput`, `configureOutput`, `CreateGlobal`, and `arrangeLayers`, do not call it either.

`closeLayerSurfaces` and the rest of `onDestroyOutput` are one step. The comment on `closeLayerSurfaces` says each layer surface is destroyed right away, which removes it from the output before `Destroy` returns. That listener does not destroy an output.

Before the first `onNewOutput` returns, the `StatusBar` pointer is nil. After it returns, the pointer stays non-nil, and only the output inside it becomes nil. `onDestroyOutput` calls `statusBar.Output()` with no nil check on the pointer. That call is safe because an output is not destroyed until the first `onNewOutput` has stored the `StatusBar`.

The model leaves out the status bar title, frame drawing, output mode and position, the four layer lists, and a client closing a panel on its own. A client close removes a surface from a live output and does not move the bar. A layer surface that arrives with no live output is destroyed and not attached, so it is not a step here.

## What the last run found

Nothing. TLC searched the whole graph. 13 distinct states, depth 5. The rule holds. There is no bug to fix in this system.

The chart view collapses a second panel opening while one panel is already up on two outputs. Those 4 steps are still in the 13 states.

## Prove a break, then put it back

This check was seen to fail. To see the bar half fail:

1. In `onDestroyOutput`, delete the block that calls `SetOutput` when the bar's output is the one being destroyed.
2. In `DestroyOutput`, leave `bar` unchanged. That is the same change in the model. Do not change the invariant.
3. Read `/statechart` on the spec.

The shortest failure is: the first output arrives and takes the bar, then that output is destroyed and the bar stays on it.

To see the panel half fail, delete the `closeLayerSurfaces` call in `onDestroyOutput`, and in `DestroyOutput` leave `panel` unchanged. The shortest failure is: the first output arrives and takes the bar, a panel opens on it, then that output is destroyed and the panel stays on it.

Restore both files after either edit. The rule holds again, on the same 13 states.

A failure you can walk through the Go functions, one action per step, is a bug in the code. A failure you cannot walk is a mistake in the model. Fix the model. Do not weaken `OutputBarAttached` so a real failure disappears.

## After the code changes

Update the action that names the step you changed, from the code, before you rerun. Then move the sync commit below forward only if the model still describes the code and you have rerun `/statechart`.

When the code moved and this skill was not used, use `/maintain-formal-verification-skill`.

## Coverage

| Code | Model action |
| --- | --- |
| `onNewOutput` calls `addOutput`, then `NewStatusBar` or `SetOutput` | `NewOutput` |
| `onNewLayerSurface` appends one surface to a live output | `NewLayerSurface` |
| `onDestroyOutput` calls `closeLayerSurfaces`, drops the output, then `SetOutput` | `DestroyOutput` |

Sync commit: `56b75563eaa95ae6aa85cd11a3206bfb2da4d46b`

That commit is the model and this skill, confirmed against `master` at `76f7ac7116c74caa75faaf36066b37143487d775`. The commit that only records this SHA does not change the model. Do not move the sync commit to it.
