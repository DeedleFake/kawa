---- MODULE OutputBar ----
\* Which live output holds kawa's status bar, and that a destroyed
\* output keeps no layer surface.
\*
\* Code, one action per indivisible step:
\*   NewOutput        onNewOutput, including addOutput, then NewStatusBar
\*                    or SetOutput (output.go). arrangeLayers follows in
\*                    the same function and does not change the bar or
\*                    the layer lists.
\*   NewLayerSurface  onNewLayerSurface appends one layer surface to a
\*                    live output (layers.go). At most one per output.
\*   DestroyOutput    onDestroyOutput calls closeLayerSurfaces, then
\*                    drops the output, then SetOutput when the bar was
\*                    on it (output.go, layers.go closeLayerSurfaces).
\*
\* The model starts with no outputs and no status bar, as Server is
\* before the first onNewOutput. Slots "a" and "b" are the two live
\* outputs. A slot can be used again after it is destroyed, which stands
\* for a later output. onNewOutput returns before any output OnDestroy.
\* closeLayerSurfaces destroys each layer surface right away, and that
\* destroy removes it before onDestroyOutput continues.

Outputs == {"a", "b"}

VARIABLES live, bar, panel
vars == <<live, bar, panel>>

Init ==
  /\ live = {}
  /\ bar = "nil"
  /\ panel = [o \in Outputs |-> FALSE]

\* onNewOutput. addOutput appends the output, then the switch gives it
\* the bar when statusBar is nil or its output is nil. A new Output
\* starts with empty layer lists.
NewOutput ==
  \E o \in Outputs \ live:
    /\ live' = live \union {o}
    /\ panel' = [panel EXCEPT ![o] = FALSE]
    /\ IF bar = "nil" THEN bar' = o ELSE UNCHANGED bar

\* onNewLayerSurface. The handler attaches the surface to a live output.
\* With no live output it destroys the surface and attaches nothing, so
\* that arrival is not a step here.
NewLayerSurface ==
  \E o \in live:
    /\ panel[o] = FALSE
    /\ panel' = [panel EXCEPT ![o] = TRUE]
    /\ UNCHANGED <<live, bar>>

\* onDestroyOutput. closeLayerSurfaces clears the layer lists before the
\* output is removed. SetOutput then moves the bar to a remaining
\* output, or to nil when none remain. With two slots, at most one
\* output remains, which is the outputs[0] the code picks.
DestroyOutput ==
  \E o \in live:
    /\ live' = live \ {o}
    /\ panel' = [panel EXCEPT ![o] = FALSE]
    /\ IF bar # o
       THEN UNCHANGED bar
       ELSE IF (live \ {o}) = {}
            THEN bar' = "nil"
            ELSE bar' = CHOOSE n \in (live \ {o}): TRUE

Next ==
  \/ NewOutput
  \/ DestroyOutput
  \/ NewLayerSurface

Spec == Init /\ [][Next]_vars

\* The bar output is nil when the list is empty, and a member of the
\* list otherwise. That is the first output taking the bar, and the bar
\* moving to a remaining output or to nil when its output is destroyed.
\* An output that is not in the list has no layer surface.
OutputBarAttached ==
  /\ IF live = {} THEN bar = "nil" ELSE bar \in live
  /\ \A o \in Outputs: o \notin live => panel[o] = FALSE

====
