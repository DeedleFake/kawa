---- MODULE WindowAnimation ----
\* How one kawa window is drawn while it opens, hides, and closes, and
\* whether its closing animation starts only for a window that the last
\* frame drawn had on screen, and only from bounds it still has.
\*
\* Code, one action per indivisible step:
\*   OnMapView          onMapView starts the open tween (view.go
\*                      onMapView, tween.go startOpenTween). It does not
\*                      set shown. The next frame does.
\*   FrameDrawn         onFrame, then updateShown. A mapped window that
\*                      is not hidden gets shown, any other loses it
\*                      (render.go onFrame, view.go updateShown).
\*   XdgClientUnmaps    an XDG commit with no buffer. It resets the
\*                      surface's geometry. The commit listener in
\*                      addXDGToplevel sees the surface unmapped and
\*                      clears shown. The view stays in its list.
\*   XwaylandWithdraws  an X11 window unmapped while it lives on, so
\*                      Xwayland dissociates. Only Mapped() changes, and
\*                      the size stays. The view stays in its list.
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
  framed,     \* the last frame drawn had the view on screen
  geomReset   \* an XDG unmap reset the view's geometry, and it hasn't mapped since

vars == <<list, mapped, shown, hiding, mode, slotted, destroyed, closing, framed, geomReset>>

Init ==
  /\ list = "floating"
  /\ mapped = FALSE
  /\ shown = FALSE
  /\ hiding = FALSE
  /\ mode = "normal"
  /\ slotted = FALSE
  /\ destroyed = FALSE
  /\ closing = FALSE
  /\ framed = FALSE
  /\ geomReset = FALSE

\* renderViews draws a mapped window in the overview in its slot, and
\* outside it at rest. A hidden window is drawn only while it shrinks.
OnScreen ==
  /\ mapped
  /\ \/ mode = "overview" /\ slotted
     \/ mode = "normal" /\ (list # "hidden" \/ hiding)

\* onMapView. In the overview, the deferred Rearrange gives it a slot.
\* A mapped surface has its geometry back. shown does not change: only
\* a frame sets it.
OnMapView ==
  /\ ~destroyed /\ ~mapped
  /\ mapped' = TRUE
  /\ geomReset' = FALSE
  /\ slotted' = (mode = "overview" \/ slotted)
  /\ UNCHANGED <<list, shown, hiding, mode, destroyed, closing, framed>>

\* updateShown after onFrame. The frame drew whatever is on screen.
FrameDrawn ==
  /\ ~destroyed
  /\ shown' = (mapped /\ list # "hidden")
  /\ framed' = OnScreen
  /\ UNCHANGED <<list, mapped, hiding, mode, slotted, destroyed, closing, geomReset>>

XdgClientUnmaps ==
  /\ ~destroyed /\ mapped
  /\ mapped' = FALSE
  /\ shown' = FALSE
  /\ geomReset' = TRUE
  /\ UNCHANGED <<list, hiding, mode, slotted, destroyed, closing, framed>>

XwaylandWithdraws ==
  /\ ~destroyed /\ mapped
  /\ mapped' = FALSE
  /\ UNCHANGED <<list, shown, hiding, mode, slotted, destroyed, closing, framed, geomReset>>

\* hideView returns when the view is already hidden. "The overview
\* already shows hidden windows, so they stay in it": no hide tween.
HideView ==
  /\ ~destroyed /\ list # "hidden"
  /\ list' = "hidden"
  /\ hiding' = (mode # "overview")
  /\ UNCHANGED <<mapped, shown, mode, slotted, destroyed, closing, framed, geomReset>>

UnhideView ==
  /\ ~destroyed /\ list = "hidden"
  /\ list' = "floating"
  /\ hiding' = FALSE
  /\ UNCHANGED <<mapped, shown, mode, slotted, destroyed, closing, framed, geomReset>>

ToggleViewTiling ==
  /\ ~destroyed /\ mapped
  /\ list' = IF list = "tiled" THEN "floating" ELSE "tiled"
  /\ hiding' = IF list = "hidden" THEN FALSE ELSE hiding
  /\ UNCHANGED <<mapped, shown, mode, slotted, destroyed, closing, framed, geomReset>>

HideTweenDone ==
  /\ hiding
  /\ hiding' = FALSE
  /\ UNCHANGED <<list, mapped, shown, mode, slotted, destroyed, closing, framed, geomReset>>

StartOverview ==
  /\ ~destroyed /\ mode = "normal"
  /\ mode' = "overview"
  /\ slotted' = mapped
  /\ hiding' = IF mapped THEN FALSE ELSE hiding
  /\ UNCHANGED <<list, mapped, shown, destroyed, closing, framed, geomReset>>

ExitOverview ==
  /\ ~destroyed /\ mode = "overview"
  /\ mode' = "normal"
  /\ hiding' = IF slotted THEN list = "hidden" ELSE hiding
  /\ slotted' = FALSE
  /\ UNCHANGED <<list, mapped, shown, destroyed, closing, framed, geomReset>>

OverviewReplaced ==
  /\ ~destroyed /\ mode = "overview"
  /\ mode' = "normal"
  /\ slotted' = FALSE
  /\ UNCHANGED <<list, mapped, shown, hiding, destroyed, closing, framed, geomReset>>

\* The view leaves every list. In the overview, Rearrange drops its
\* slot.
OnDestroyView ==
  /\ ~destroyed
  /\ destroyed' = TRUE
  /\ closing' = (shown /\ list # "hidden" /\ mode # "overview")
  /\ slotted' = FALSE
  /\ UNCHANGED <<list, mapped, shown, hiding, mode, framed, geomReset>>

Done ==
  /\ destroyed
  /\ UNCHANGED vars

Next ==
  \/ OnMapView
  \/ FrameDrawn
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

\* A window that is closed while it isn't visible plays no animation.
\* startClosing runs only for a window that the last frame drawn had on
\* screen.
ClosingStartsWhereDrawn ==
  closing => framed

\* startClosing draws from view.Bounds(). An XDG unmap resets the
\* geometry, and an empty rect fills the output, so a window in that
\* state must not close with an animation.
ClosingStartsFromBounds ==
  closing => ~geomReset

\* The hide tween and the overview draw a window away from where
\* startClosing would start, so neither lets a closing animation start.
ClosingStartsAtRest ==
  closing => (list # "hidden" /\ mode = "normal")

====
