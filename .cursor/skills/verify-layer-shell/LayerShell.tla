---- MODULE LayerShell ----
\* One layer surface's list membership and its keyboard grab.
\*
\* Code, one action per indivisible step:
\*   New      onNewLayerSurface. One output exists, so the surface is
\*            appended to the pending layer's list. Focus is not updated.
\*   Map      the surface OnMap listener. arrangeLayers, then updateLayerFocus.
\*   Unmap    the surface OnUnmap listener. arrangeLayers, then updateLayerFocus.
\*   Commit   onLayerSurfaceCommit. A layer change and a keyboard-interactivity
\*            bit are different. updateLayerFocus runs when either is set.
\*   Destroy  onDestroyLayerSurface. Release, removeLayerSurface, arrangeLayers.
\*            updateLayerFocus is not called.
\*   Done     the surface is already destroyed.
\*
\* arrangeLayers only places the surface. Anchor geometry is left out.
\* removeLayerSurface, exclusiveLayer, focusLayer, updateLayerFocus, and
\* restoreFocus run inside the actions above. They are not separate events.
\*
\* The handlers do not order unmap before destroy. Map, Unmap, Commit, and
\* Destroy are separate actions. onDestroyLayerSurface does not read Mapped
\* and does not call updateLayerFocus.
\*
\* wlroots 0.20.2 calls wlr_surface_unmap, and that unmap listener runs,
\* before the layer-surface destroy listener. Destroy is therefore taken
\* only while the surface is already unmapped. The keyboard result for
\* destroy depends on this. A layer change while the surface stays mapped
\* does not.
\*
\* A buffer cannot be committed before the first commit has configured the
\* surface, so Map is taken only after a Commit.

EXTENDS FiniteSets, Integers

Layers == {"background", "bottom", "top", "overlay"}
Kis == {"none", "onDemand", "exclusive"}

\* One ordinary view stays in the floating list. The tiled list stays empty.
\* It is both the previous view and the top floating view.
ViewInFloating == TRUE
ViewInTiled == FALSE

VARIABLES phase, layer, lists, mapped, ki, focus, prev, ready
vars == <<phase, layer, lists, mapped, ki, focus, prev, ready>>

\* restoreFocus picks prevFocus when that view is still floating or tiled,
\* else the top floating view, else the top tiled view, else nothing.
Target(pv) ==
  IF pv = "view" /\ (ViewInFloating \/ ViewInTiled)
  THEN "view"
  ELSE IF ViewInFloating
       THEN "view"
       ELSE IF ViewInTiled
            THEN "view"
            ELSE "nothing"

\* exclusiveLayer: mapped, exclusive, and present in the overlay or top list.
IsExclusive(m, lay, k, ls) ==
  /\ m
  /\ k = "exclusive"
  /\ lay \in ls
  /\ lay \in {"overlay", "top"}

\* focusedLayer finds the surface only while the seat focuses it and it is
\* still in some layer list. layerForSurface does not see a removed surface.
Found(foc, ls) ==
  foc = "layer" /\ ls # {}

\* updateLayerFocus, then focusLayer or restoreFocus, as those functions return.
\* m, lay, k, and ls are the values the functions read, which for Map and
\* Unmap are the values after mapped changes.
FocusUpdate(m, lay, k, ls, foc, pv) ==
  IF IsExclusive(m, lay, k, ls)
  THEN IF foc = "layer"
       THEN <<foc, pv>>
       ELSE <<"layer", IF foc = "view" THEN "view" ELSE pv>>
  ELSE IF Found(foc, ls)
       THEN IF m /\ (k = "onDemand" \/ (k = "exclusive" /\ lay \in {"overlay", "top"}))
            THEN <<foc, pv>>
            ELSE <<Target(pv), "nothing">>
       ELSE <<foc, pv>>

Init ==
  /\ phase = "absent"
  /\ layer = "none"
  /\ lists = {}
  /\ mapped = FALSE
  /\ ki = "none"
  /\ focus = "view"
  /\ prev = "nothing"
  /\ ready = FALSE

New ==
  \E L \in Layers :
    /\ phase = "absent"
    /\ phase' = "live"
    /\ layer' = L
    /\ lists' = {L}
    /\ mapped' = FALSE
    /\ ki' = "none"
    /\ ready' = FALSE
    /\ UNCHANGED <<focus, prev>>

Map ==
  /\ phase = "live"
  /\ ready
  /\ mapped = FALSE
  /\ mapped' = TRUE
  /\ LET np == FocusUpdate(TRUE, layer, ki, lists, focus, prev)
     IN /\ focus' = np[1]
        /\ prev' = np[2]
  /\ UNCHANGED <<phase, layer, lists, ki, ready>>

Unmap ==
  /\ phase = "live"
  /\ mapped = TRUE
  /\ mapped' = FALSE
  /\ LET np == FocusUpdate(FALSE, layer, ki, lists, focus, prev)
     IN /\ focus' = np[1]
        /\ prev' = np[2]
  /\ UNCHANGED <<phase, layer, lists, ki, ready>>

\* A keyboard value changes only when the client sets keyboard interactivity,
\* which sets the keyboard bit. A layer change is a separate bit. The handler
\* moves the surface whenever current.Layer differs, and calls
\* updateLayerFocus only when the keyboard bit is set. The first commit
\* marks the surface ready. That is the initial commit, which has no buffer.
Commit ==
  \E newLayer \in Layers, newKi \in Kis, kiBit \in BOOLEAN :
    /\ phase = "live"
    /\ \/ newKi = ki
       \/ kiBit
    /\ LET k == IF kiBit THEN newKi ELSE ki
           ls == IF newLayer = layer THEN lists ELSE ((lists \ {layer}) \union {newLayer})
           np == IF kiBit \/ newLayer # layer
                 THEN FocusUpdate(mapped, newLayer, k, ls, focus, prev)
                 ELSE <<focus, prev>>
       IN /\ layer' = newLayer
          /\ lists' = ls
          /\ ki' = k
          /\ focus' = np[1]
          /\ prev' = np[2]
    /\ ready' = TRUE
    /\ UNCHANGED <<phase, mapped>>

Destroy ==
  /\ phase = "live"
  /\ mapped = FALSE
  /\ phase' = "dead"
  /\ lists' = {}
  /\ UNCHANGED <<layer, mapped, ki, focus, prev, ready>>

Done ==
  /\ phase = "dead"
  /\ UNCHANGED vars

Next ==
  \/ New
  \/ Map
  \/ Unmap
  \/ Commit
  \/ Destroy
  \/ Done

Spec == Init /\ [][Next]_vars

\* The surface is in at most one layer list. While it has the keyboard it is
\* a live mapped surface whose interactivity is not none, and exclusive
\* interactivity is only on the overlay or top layer. Otherwise the keyboard
\* is on the view restoreFocus would pick.
Eligible ==
  /\ phase = "live"
  /\ mapped
  /\ ki # "none"
  /\ (ki = "exclusive" => layer \in {"overlay", "top"})

LayerFocusReturns ==
  /\ Cardinality(lists) <= 1
  /\ (focus = "layer" => Eligible)
  /\ (focus # "layer" => focus = Target(prev))

====
