---- MODULE WindowResidence ----
\* Where one kawa window lives, and whether it has the keyboard.
\*
\* Counts, not an enum. One view.
\*   views    copies in server.views (floating)
\*   tiled    copies in server.tiled
\*   hidden   copies in server.hidden
\*   mapped   View.Mapped(). hideView does not change it.
\*   focused  the seat keyboard is on this view (keyboardEnter)
\*   destroyed  onDestroyView has run
\*   crashed  slices.Index returned -1 and slices.Delete ran.
\*            Go panics on slices.Delete(s, -1, 0). No i >= 0 guard
\*            is added here unless the function has one.
\*
\* Code, one action per indivisible step:
\*   Init                 addView has appended this view (view.go addView).
\*   OnMapView            onMapView centers the view and does not focus
\*                        (view.go onMapView, the branch with no newViews
\*                        entry and activate false).
\*   OnMapViewAndFocus    onMapView then focusView (view.go onMapView, the
\*                        newViews branch or activate true).
\*   HideView             hideView, including untileView when the view is
\*                        tiled (view.go hideView, untileView).
\*   UnhideView           unhideView then removeHidden (view.go unhideView,
\*                        removeHidden). Callers only reach it while the
\*                        view is in hidden.
\*   ToggleViewTiling     toggleViewTiling, then untileView or tileView
\*                        (view.go toggleViewTiling, tileView, untileView).
\*   FocusView            focusView then bringViewToFront, for a click or
\*                        an activation of a view that is not hidden
\*                        (view.go focusView, bringViewToFront).
\*   OnDestroyView        onDestroyView (view.go onDestroyView).
\*
\* Xwayland OnAssociate and OnDissociate are not actions. Associate only
\* installs the map listener. Dissociate only destroys that listener.
\* Neither writes views, tiled, or hidden, and neither writes mapped.
\* After dissociate, Mapped() is false because the surface is gone. This
\* model does not include that later read. tileView returns before the
\* index when Mapped() is false.

EXTENDS Integers

VARIABLES views, tiled, hidden, mapped, focused, destroyed, crashed
vars == <<views, tiled, hidden, mapped, focused, destroyed, crashed>>

\* A third copy is the same promise break as the second. The constraint
\* stops the search there. It is not a guard in the Go.
MaxCopies == 2

Init ==
  /\ views = 1
  /\ tiled = 0
  /\ hidden = 0
  /\ mapped = FALSE
  /\ focused = FALSE
  /\ destroyed = FALSE
  /\ crashed = FALSE

\* focusView returns immediately when the view is hidden, so the
\* keyboard stays where it was. Otherwise it gives this view the
\* keyboard, then bringViewToFront. A missing floating index returns
\* without deleting.
GaveKeyboard ==
  /\ IF hidden > 0 THEN
       UNCHANGED <<views, tiled, hidden, focused, destroyed, crashed>>
     ELSE
       /\ focused' = TRUE
       /\ UNCHANGED <<views, tiled, hidden, destroyed, crashed>>

OnMapView ==
  /\ destroyed = FALSE
  /\ crashed = FALSE
  /\ mapped = FALSE
  /\ mapped' = TRUE
  /\ UNCHANGED <<views, tiled, hidden, focused, destroyed, crashed>>

OnMapViewAndFocus ==
  /\ destroyed = FALSE
  /\ crashed = FALSE
  /\ mapped = FALSE
  /\ mapped' = TRUE
  /\ GaveKeyboard

\* hideView returns when the view is already hidden. Otherwise it
\* moves the view into hidden and, when that view has the keyboard,
\* gives the keyboard to the next visible window or to nobody.
\* One window means the next visible window does not exist.
HideView ==
  /\ destroyed = FALSE
  /\ crashed = FALSE
  /\ IF hidden > 0 THEN
       UNCHANGED vars
     ELSE IF tiled > 0 THEN
       /\ tiled' = tiled - 1
       /\ views' = 0
       /\ hidden' = hidden + 1
       /\ focused' = FALSE
       /\ UNCHANGED <<mapped, destroyed, crashed>>
     ELSE
       /\ views' = IF views > 0 THEN views - 1 ELSE views
       /\ hidden' = hidden + 1
       /\ focused' = FALSE
       /\ UNCHANGED <<tiled, mapped, destroyed, crashed>>

\* unhideView. The menu item and activateView only call it while the
\* view is in hidden, so Index is not -1 on those paths. The function
\* itself does not check. removeHidden then deletes that one copy.
\* The view is appended to views before focusView, so bringViewToFront
\* finds it.
UnhideView ==
  /\ destroyed = FALSE
  /\ crashed = FALSE
  /\ hidden > 0
  /\ hidden' = hidden - 1
  /\ views' = views + 1
  /\ focused' = TRUE
  /\ UNCHANGED <<tiled, mapped, destroyed, crashed>>

\* toggleViewTiling. A hidden mapped window is removed from hidden and
\* then tiled. A mapped window that is in no list returns before the
\* delete. An unmapped window returns before the index.
ToggleViewTiling ==
  /\ destroyed = FALSE
  /\ crashed = FALSE
  /\ IF tiled > 0 THEN
       /\ tiled' = tiled - 1
       /\ views' = views + 1
       /\ focused' = TRUE
       /\ UNCHANGED <<hidden, mapped, destroyed, crashed>>
     ELSE IF mapped /\ hidden > 0 THEN
       /\ hidden' = hidden - 1
       /\ tiled' = tiled + 1
       /\ focused' = TRUE
       /\ UNCHANGED <<views, mapped, destroyed, crashed>>
     ELSE IF mapped /\ views > 0 THEN
       /\ views' = views - 1
       /\ tiled' = tiled + 1
       /\ focused' = TRUE
       /\ UNCHANGED <<hidden, mapped, destroyed, crashed>>
     ELSE
       UNCHANGED vars

\* A click or an activation that is not hidden. surfaceAt does not
\* search hidden, and activateView unhides first. Already focused is a
\* return before bringViewToFront, so this step is only the transition
\* that gives the view the keyboard.
FocusView ==
  /\ destroyed = FALSE
  /\ crashed = FALSE
  /\ mapped = TRUE
  /\ focused = FALSE
  /\ views > 0 \/ tiled > 0
  /\ GaveKeyboard
  /\ UNCHANGED <<mapped>>

\* onDestroyView removes one copy from each list, and only when the
\* index is >= 0. One view, so the "focus some other view" branch does
\* not run, and the keyboard is left where it was. Listeners are
\* released, so later requests do not run.
OnDestroyView ==
  /\ destroyed = FALSE
  /\ crashed = FALSE
  /\ hidden' = IF hidden > 0 THEN hidden - 1 ELSE hidden
  /\ views' = IF views > 0 THEN views - 1 ELSE views
  /\ tiled' = IF tiled > 0 THEN tiled - 1 ELSE tiled
  /\ destroyed' = TRUE
  /\ UNCHANGED <<mapped, focused, crashed>>

Next ==
  \/ OnMapView
  \/ OnMapViewAndFocus
  \/ HideView
  \/ UnhideView
  \/ ToggleViewTiling
  \/ FocusView
  \/ OnDestroyView

Spec == Init /\ [][Next]_vars

\* At most one list and no second copy, no delete of a missing index,
\* and a hidden view does not have the keyboard.
OneListAndNoHiddenFocus ==
  /\ crashed = FALSE
  /\ views + tiled + hidden <= 1
  /\ hidden = 0 \/ focused = FALSE

CountsInBound ==
  /\ views >= 0 /\ views <= MaxCopies
  /\ tiled >= 0 /\ tiled <= MaxCopies
  /\ hidden >= 0 /\ hidden <= MaxCopies

====
