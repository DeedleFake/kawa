---- MODULE WindowAnimation ----
\* How one kawa window is drawn while it opens, hides, and closes, and
\* whether its closing animation starts only for a window that the last
\* frame drawn had on screen, and only from the rect that frame had it
\* at.
\*
\* Code, one action per indivisible step:
\*   OnMapView          onMapView starts the open tween (view.go
\*                      onMapView, tween.go startOpenTween). It does not
\*                      set shownFrame. The next frame does.
\*   FrameDrawn         onFrame, then updateShown. A mapped window that
\*                      is not hidden gets the rect it rests in as its
\*                      shownFrame, any other loses it (render.go
\*                      onFrame, view.go updateShown, tween.go
\*                      restFrame).
\*   XdgClientUnmaps    an XDG commit with no buffer. It resets the
\*                      surface's geometry. kawa does nothing else
\*                      (addXDGToplevel commit listener). The view
\*                      stays in its list.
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
\*                      has a shownFrame, is not hidden, and the mode is
\*                      not a ViewArranger. It starts from shownFrame
\*                      (view.go onDestroyView, tween.go startClosing).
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
  shownFrame, \* view.shownFrame: none, or the rect updateShown read from view.Bounds()
  hiding,     \* view.hiding(now): a hide tween is running
  mode,       \* normal, overview
  slotted,    \* the overview gave the view a slot, at its last Rearrange
  destroyed,  \* onDestroyView has run
  closing,    \* startClosing ran for this view
  closingRect, \* the rect startClosing started from, or none
  framed,     \* the last frame drawn had the view on screen
  geomReset   \* an XDG unmap reset the view's geometry, and it hasn't mapped since

vars == <<list, mapped, shownFrame, hiding, mode, slotted, destroyed, closing, closingRect, framed, geomReset>>

Init ==
  /\ list = "floating"
  /\ mapped = FALSE
  /\ shownFrame = "none"
  /\ hiding = FALSE
  /\ mode = "normal"
  /\ slotted = FALSE
  /\ destroyed = FALSE
  /\ closing = FALSE
  /\ closingRect = "none"
  /\ framed = FALSE
  /\ geomReset = FALSE

\* The rect view.Bounds() returns. An XDG unmap resets the geometry, and
\* it stays reset until the surface maps again.
Bounds == IF geomReset THEN "empty" ELSE "rest"

\* renderViews draws a mapped window in the overview in its slot, and
\* outside it at rest. A hidden window is drawn only while it shrinks.
OnScreen ==
  /\ mapped
  /\ \/ mode = "overview" /\ slotted
     \/ mode = "normal" /\ (list # "hidden" \/ hiding)

\* onMapView. In the overview, the deferred Rearrange gives it a slot.
\* A mapped surface has its geometry back. shownFrame does not change:
\* only a frame sets it.
OnMapView ==
  /\ ~destroyed /\ ~mapped
  /\ mapped' = TRUE
  /\ geomReset' = FALSE
  /\ slotted' = (mode = "overview" \/ slotted)
  /\ UNCHANGED <<list, shownFrame, hiding, mode, destroyed, closing, closingRect, framed>>

\* updateShown after onFrame. The frame drew whatever is on screen.
\* updateShown records the rect that a mapped window rests in, even in
\* the overview, which draws it in a slot.
FrameDrawn ==
  /\ ~destroyed
  /\ shownFrame' = IF mapped /\ list # "hidden" THEN Bounds ELSE "none"
  /\ framed' = OnScreen
  /\ UNCHANGED <<list, mapped, hiding, mode, slotted, destroyed, closing, closingRect, geomReset>>

XdgClientUnmaps ==
  /\ ~destroyed /\ mapped
  /\ mapped' = FALSE
  /\ geomReset' = TRUE
  /\ UNCHANGED <<list, shownFrame, hiding, mode, slotted, destroyed, closing, closingRect, framed>>

XwaylandWithdraws ==
  /\ ~destroyed /\ mapped
  /\ mapped' = FALSE
  /\ UNCHANGED <<list, shownFrame, hiding, mode, slotted, destroyed, closing, closingRect, framed, geomReset>>

\* hideView returns when the view is already hidden. "The overview
\* already shows hidden windows, so they stay in it": no hide tween.
HideView ==
  /\ ~destroyed /\ list # "hidden"
  /\ list' = "hidden"
  /\ hiding' = (mode # "overview")
  /\ UNCHANGED <<mapped, shownFrame, mode, slotted, destroyed, closing, closingRect, framed, geomReset>>

UnhideView ==
  /\ ~destroyed /\ list = "hidden"
  /\ list' = "floating"
  /\ hiding' = FALSE
  /\ UNCHANGED <<mapped, shownFrame, mode, slotted, destroyed, closing, closingRect, framed, geomReset>>

ToggleViewTiling ==
  /\ ~destroyed /\ mapped
  /\ list' = IF list = "tiled" THEN "floating" ELSE "tiled"
  /\ hiding' = IF list = "hidden" THEN FALSE ELSE hiding
  /\ UNCHANGED <<mapped, shownFrame, mode, slotted, destroyed, closing, closingRect, framed, geomReset>>

HideTweenDone ==
  /\ hiding
  /\ hiding' = FALSE
  /\ UNCHANGED <<list, mapped, shownFrame, mode, slotted, destroyed, closing, closingRect, framed, geomReset>>

StartOverview ==
  /\ ~destroyed /\ mode = "normal"
  /\ mode' = "overview"
  /\ slotted' = mapped
  /\ hiding' = IF mapped THEN FALSE ELSE hiding
  /\ UNCHANGED <<list, mapped, shownFrame, destroyed, closing, closingRect, framed, geomReset>>

ExitOverview ==
  /\ ~destroyed /\ mode = "overview"
  /\ mode' = "normal"
  /\ hiding' = IF slotted THEN list = "hidden" ELSE hiding
  /\ slotted' = FALSE
  /\ UNCHANGED <<list, mapped, shownFrame, destroyed, closing, closingRect, framed, geomReset>>

OverviewReplaced ==
  /\ ~destroyed /\ mode = "overview"
  /\ mode' = "normal"
  /\ slotted' = FALSE
  /\ UNCHANGED <<list, mapped, shownFrame, hiding, destroyed, closing, closingRect, framed, geomReset>>

\* The view leaves every list. In the overview, Rearrange drops its
\* slot.
OnDestroyView ==
  /\ ~destroyed
  /\ destroyed' = TRUE
  /\ closing' = (shownFrame # "none" /\ list # "hidden" /\ mode # "overview")
  /\ closingRect' = IF closing' THEN shownFrame ELSE "none"
  /\ slotted' = FALSE
  /\ UNCHANGED <<list, mapped, shownFrame, hiding, mode, framed, geomReset>>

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

\* startClosing draws from the rect the last frame had the window at,
\* not from view.Bounds(). An XDG unmap resets the geometry, and an
\* empty rect fills the output, so a window in that state must close
\* from the rect it was drawn at.
ClosingStartsFromShownFrame ==
  closing => closingRect = "rest"

\* The hide tween and the overview draw a window away from where
\* startClosing would start, so neither lets a closing animation start.
ClosingStartsAtRest ==
  closing => (list # "hidden" /\ mode = "normal")

====
