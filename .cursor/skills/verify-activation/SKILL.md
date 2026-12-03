---
name: verify-activation
description: "Check who may take the keyboard through xdg-activation, and what a request remembers before the window maps. Use when a change touches activation tokens, activationAllowed, onRequestActivate, activateView, focusView's exclusive-layer return, or onMapView's activateOnMap path."
---

# Verify activation

A client takes the keyboard only with a trusted token, or with a token that has a seat and whose surface had the keyboard when the token was made or has it now. A request before map is stored once and applied on map. A denied request does not focus. While the window is unmapped, attention is clear whenever an allow is stored for map. A token kawa creates for a program it is about to start is still trusted when that request is decided.

A client steals the keyboard without a user gesture, or a window kawa itself started never gets focus.

## When a change touches this

Read the diff for any of these:

- `trackActivationToken`, `newActivationToken`, `activationAllowed`, `onRequestActivate`, `activateView`, and `setViewAttention` in `internal/kawa/activation.go`
- `focusView` and `onMapView` in `internal/kawa/view.go`
- `exec` and `onExited` in `internal/kawa/server.go`, where they create the trusted token and clear `newViews`
- `startBorderResizeFrom` in `internal/kawa/mode.go`, which the drag arm of `onMapView` calls
- `focusLayer` and `restoreFocus` in `internal/kawa/layers.go`, only for the exclusive-layer boolean `focusView` reads

A change that only renames a log line, or that edits the attention border drawing, does not touch this check. Anything that reorders the token record, the allow decision, or the map-time focus does.

## The check

The question is whether a client request, a token kawa just made, and map can combine so the wrong window gets the keyboard. That is a model-checking question. The model is TLA+. TLC is the checker. Java 21 is enough. The pinned jar is TLC 1.7.4.

Read `/statechart` and run it on `Activation.tla`. The config file and the view module sit in this directory. `/statechart` reads the result. Do not copy its flags into this skill. They change between machines.

If `mise` is not installed, set `TLA2TOOLS` to a `tla2tools.jar` of version 1.7.4 and `JAVA` to Java 11 or later. `/statechart` uses those variables.

Each action in `Activation.tla` names the function it stands for. One action is one step in that function. Names match the code.

`deedles.dev/wlr` `CreateToken` calls `wlr_xdg_activation_token_v1_create` and returns. `OnNewToken` only listens for `events.new_token`. In wlroots 0.20.2 that signal is emitted from the client commit (`token_handle_commit`), not from `wlr_xdg_activation_token_v1_create`. A token kawa creates and a token a client commits are separate paths. There is no second `trackActivationToken` that replaces the trusted entry. The promise about trusted tokens is what `activationAllowed` reads at request time.

## What holds

`ActivationPromise` is the promise above.

The model has one window, one compositor token, one client token, and one other surface. The keyboard is nowhere, on this window, on that other surface, or on the exclusive layer. It leaves out hidden windows, popups, a second window, token timeout, a failed `CreateToken`, and the `onMapView` return when no output exists. The view is not hidden, so `activateView` calls `focusView`. `unhideView` also calls `focusView`, so a hidden allow has the same keyboard result. Exclusive layer is a boolean the environment sets. Layer lists are not in the model.

Both arms of the `newViews` return call `focusView`. A drag goes through `startBorderResizeFrom`. No drag calls `focusView` directly.

## What the last run found

Nothing to fix. TLC searched the whole graph. 15004 states. `ActivationPromise` holds.

An earlier wording said a denied request always sets attention. That wording fails on this path. kawa starts a program and makes a trusted token. A client commits its own token, with no seat. The client asks to be activated with kawa's token before map, and kawa stores the allow. The client asks again with its own token. That request is denied. Attention stays clear, because `attention` is `!activateOnMap` and the allow is still stored. The window takes the keyboard on map. The denial does not focus, and it does not cancel the allow. That is the code in `onRequestActivate`. It is not a bug.

The check now says attention is clear whenever an allow is stored for map, and a denied request does not focus. Do not change the Go so that a later denial sets attention while `activateOnMap` is still true. That would mark a window that is about to be focused.

## Prove a break, then put it back

This check was seen to fail on a second edit, and then the original failure came back.

1. In `activationAllowed`, delete the trusted short-circuit, the `if` that returns true when `info.trusted` is set. The seat check then refuses the token from `newActivationToken`, because `CreateToken` sets no seat.
2. In `Activation.tla`, set `CompositorAllowed` to `FALSE`. That is the same change in the model. Do not change `ActivationPromise`.
3. Read `/statechart` on the spec.

The shortest failure is: kawa starts a program and makes a trusted token, then the client asks to be activated, and kawa's token was refused. Restore both files. The rule holds again, on the same 15004 states.

A failure you can walk through the Go functions, one action per step, is a bug in the code. A failure you cannot walk is a mistake in the model. Fix the model. Do not weaken `ActivationPromise` so a real failure disappears. The clear attention after a stored allow is not one of those failures.

## After the code changes

Update the action that names the step you changed, from the code, before you rerun. Then move the sync commit below forward only if the model still describes the code and you have rerun `/statechart`.

When the code moved and this skill was not used, use `/maintain-formal-verification-skill`.

## Coverage

| Code | Model action |
| --- | --- |
| `exec` calls `newActivationToken` and `trackActivationToken` with `trusted` | `ExecProgram` |
| `OnNewToken` calls `trackActivationToken` with `hadFocus` | `ClientNewToken` |
| `onRequestActivate`, `activationAllowed`, `setViewAttention`, `activateView`, `focusView` | `RequestActivate` |
| `onMapView`, including the `newViews` return and `startBorderResizeFrom` | `MapView` |
| `onExited` deletes `newViews` | `ProgramExits` |
| `onCursorButton` press and release | `PointerDown`, `PointerUp` |
| `CursorButtonPressed` calls `focusView` on this window | `PointerFocusesView` |
| `inputModeOverview.exit` calls `focusView` on the window that was clicked, after `unhideView` when it was hidden | `PointerFocusesView` |
| the seat focus leaves this window, which `surfaceHasFocus` reads | `PointerFocusesAway` |
| `focusLayer` when `exclusiveLayer()` is set | `ExclusiveLayerOn` |
| `restoreFocus` when that boolean clears | `ExclusiveLayerOff` |

Sync commit: `d1979ed06e4e36af1f12eddd5b3ebadd8a3b6f26`

That commit is the model and this skill, confirmed against `master` at `76f7ac7116c74caa75faaf36066b37143487d775`. The commit that only records this SHA does not change the model. Do not move the sync commit to it.
