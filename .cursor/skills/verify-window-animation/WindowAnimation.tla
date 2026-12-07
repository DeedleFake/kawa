---- MODULE WindowAnimation ----
\* How one kawa window is drawn while it opens, hides, and closes, and
\* whether its closing animation starts only where the window was on
\* screen.
\*
\* Code, one action per indivisible step:
\*   OnMapView          onMapView sets shown and starts the open tween
\*                      (view.go onMapView, tween.go startOpenTween).
\*   XdgClientUnmaps    an XDG commit with no buffer. The commit listener
\*                      in addXDGToplevel sees the surface unmapped and
\*                      clears shown. The view stays in its list.
\*   XwaylandWithdraws  an X11 window unmapped while it lives on, so
\*                      Xwayland dissociates. Only Mapped() changes.
\*                      The view stays in its list.
\*   HideView           hideView. Outside the overview it starts the hide
\*                      tween (view.go hideView, tween.go startHideTween).
\*   UnhideView         unhideView starts a bounds tween from half size
\*                      (view.go unhideView).
\*   ToggleViewTiling   toggleViewTiling, tileView, untileView. tileView
\*                      returns when the view is not mapped, and unhides
\*                      a hidden view before it tiles.
\*   HideTweenDone      onFrame after tweenDuration. The hide tween ends
\*                      and renderViews stops drawing the hidden view.
\*   StartOverview      startOverview, then Rearrange. Every mapped
\*                      window gets a slot and a bounds tween, which
\*                      replaces a hide tween (overview.go).
\*   ExitOverview       inputModeOverview.exit. A slotted hidden window
\*                      gets a hide tween, any other slot a bounds tween.
\*   OverviewReplaced   startMove, startBorderResize, or
\*                      startBorderResizeFrom while the overview is open.
\*                      The mode changes and exit does not run.
\*   OnDestroyView      onDestroyView. startClosing runs when the view
\*                      is shown, not hidden, and the mode is not a
\*                      ViewArranger (view.go onDestroyView).
\*
\* A window that is destroyed while mapped is unmapped first, by
\* wlroots for XDG and by the X11 UnmapNotify for Xwayland, with no
\* frame between. OnDestroyView is both steps.
\*
\* One window, after addView put it in server.views. "normal" stands for
\* every mode that is not the overview. Tween timing is not state: a
\* tween is running or done. The open and bounds tweens only change
\* where the window is drawn, not whether, so they are not variables.

VARIABLES
  list,       \* floating, tiled, hidden
  mapped,     \* View.Mapped()
  shown,      \* view.shown
  hiding,     \* view.hiding(now): a hide tween is running
  mode,       \* normal, overview
  slotted,    \* the overview gave the view a slot, at its last Rearrange
  destroyed,  \* onDestroyView has run
  closing,    \* startClosing ran for this view
  restDrawn   \* at destroy, the view was drawn where it rests

vars == <<list, mapped, shown, hiding, mode, slotted, destroyed, closing, restDrawn>>

Init ==
  /\ list = "floating"
  /\ mapped = FALSE
  /\ shown = FALSE
  /\ hiding = FALSE
  /\ mode = "normal"
  /\ slotted = FALSE
  /\ destroyed = FALSE
  /\ closing = FALSE
  /\ restDrawn = FALSE

\* renderViews outside the overview: the tiled and floating windows
\* where they rest, skipping one that is not mapped.
DrawnAtRest == mapped /\ mode = "normal" /\ list \in {"floating", "tiled"}

\* onMapView. In the overview, the deferred Rearrange gives it a slot.
OnMapView ==
  /\ ~destroyed /\ ~mapped
  /\ mapped' = TRUE
  /\ shown' = TRUE
  /\ slotted' = (mode = "overview" \/ slotted)
  /\ UNCHANGED <<list, hiding, mode, destroyed, closing, restDrawn>>

XdgClientUnmaps ==
  /\ ~destroyed /\ mapped
  /\ mapped' = FALSE
  /\ shown' = FALSE
  /\ UNCHANGED <<list, hiding, mode, slotted, destroyed, closing, restDrawn>>

XwaylandWithdraws ==
  /\ ~destroyed /\ mapped
  /\ mapped' = FALSE
  /\ UNCHANGED <<list, shown, hiding, mode, slotted, destroyed, closing, restDrawn>>

\* hideView returns when the view is already hidden. "The overview
\* already shows hidden windows, so they stay in it": no hide tween.
HideView ==
  /\ ~destroyed /\ list # "hidden"
  /\ list' = "hidden"
  /\ hiding' = (mode # "overview")
  /\ UNCHANGED <<mapped, shown, mode, slotted, destroyed, closing, restDrawn>>

UnhideView ==
  /\ ~destroyed /\ list = "hidden"
  /\ list' = "floating"
  /\ hiding' = FALSE
  /\ UNCHANGED <<mapped, shown, mode, slotted, destroyed, closing, restDrawn>>

ToggleViewTiling ==
  /\ ~destroyed /\ mapped
  /\ list' = IF list = "tiled" THEN "floating" ELSE "tiled"
  /\ hiding' = IF list = "hidden" THEN FALSE ELSE hiding
  /\ UNCHANGED <<mapped, shown, mode, slotted, destroyed, closing, restDrawn>>

HideTweenDone ==
  /\ hiding
  /\ hiding' = FALSE
  /\ UNCHANGED <<list, mapped, shown, mode, slotted, destroyed, closing, restDrawn>>

StartOverview ==
  /\ ~destroyed /\ mode = "normal"
  /\ mode' = "overview"
  /\ slotted' = mapped
  /\ hiding' = IF mapped THEN FALSE ELSE hiding
  /\ UNCHANGED <<list, mapped, shown, destroyed, closing, restDrawn>>

ExitOverview ==
  /\ ~destroyed /\ mode = "overview"
  /\ mode' = "normal"
  /\ hiding' = IF slotted THEN list = "hidden" ELSE hiding
  /\ slotted' = FALSE
  /\ UNCHANGED <<list, mapped, shown, destroyed, closing, restDrawn>>

OverviewReplaced ==
  /\ ~destroyed /\ mode = "overview"
  /\ mode' = "normal"
  /\ slotted' = FALSE
  /\ UNCHANGED <<list, mapped, shown, hiding, destroyed, closing, restDrawn>>

\* The view leaves every list. In the overview, Rearrange drops its
\* slot.
OnDestroyView ==
  /\ ~destroyed
  /\ destroyed' = TRUE
  /\ closing' = (shown /\ list # "hidden" /\ mode # "overview")
  /\ restDrawn' = DrawnAtRest
  /\ slotted' = FALSE
  /\ UNCHANGED <<list, mapped, shown, hiding, mode>>

Done ==
  /\ destroyed
  /\ UNCHANGED vars

Next ==
  \/ OnMapView
  \/ XdgClientUnmaps
  \/ XwaylandWithdraws
  \/ HideView
  \/ UnhideView
  \/ ToggleViewTiling
  \/ HideTweenDone
  \/ StartOverview
  \/ ExitOverview
  \/ OverviewReplaced
  \/ OnDestroyView
  \/ Done

Spec == Init /\ [][Next]_vars

\* startClosing draws the window "closing, in the place that view is".
\* It must start only when the window was drawn there.
ClosingStartsWhereDrawn ==
  closing => restDrawn

====
