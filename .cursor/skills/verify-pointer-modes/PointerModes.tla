---- MODULE PointerModes ----
\* kawa's input modes: which mode is active, whether a pointer button
\* or key release is handed to the seat only after its press, and
\* whether the overview dim is on only while the overview is open.
\*
\* Code, one action per indivisible step. onCursorButton updates
\* server.pressed (and clears superTap on a press) before it calls the
\* mode, and nothing runs between those, so each press or release
\* action includes them.
\*
\*   NormalPressStatusBar   inputModeNormal.CursorButtonPressed, status bar
\*   NormalPressLayer       inputModeNormal.CursorButtonPressed, layer
\*   NormalPressEmpty       inputModeNormal.CursorButtonPressed, no view
\*   NormalPressSurface     inputModeNormal.CursorButtonPressed, view, no edge
\*   NormalPressBorder      inputModeNormal.CursorButtonPressed, view border
\*   NormalRelease          inputModeNormal.CursorButtonReleased
\*   MovePress              onCursorButton while inputModeMove has no press
\*   MoveRelease            inputModeMove.CursorButtonReleased
\*   BorderPress            onCursorButton while inputModeBorderResize has no press
\*   BorderRelease          inputModeBorderResize.CursorButtonReleased
\*   MenuPress              onCursorButton while inputModeMenu has no press
\*   MenuRelease            inputModeMenu.CursorButtonReleased, then Menu.Select
\*   SelectPress            inputModeSelectView.CursorButtonPressed
\*   SelectRelease          onCursorButton while inputModeSelectView has no release
\*   ResizePress            inputModeResize.CursorButtonPressed
\*   ResizeRelease          inputModeResize.CursorButtonReleased
\*   NewPress               inputModeNew.CursorButtonPressed
\*   NewRelease             inputModeNew.CursorButtonReleased
\*   ResizeDrag             inputModeResize.CursorMoved, then startBorderResizeFrom
\*   NewDrag                inputModeNew.CursorMoved, sets started, exec
\*   XdgRequestMove         XDG OnRequestMove in view.go
\*   XdgRequestResize       XDG OnRequestResize in view.go
\*   XwaylandRequestMove    Xwayland OnRequestMove in view.go
\*   XwaylandRequestResize  Xwayland OnRequestResize in view.go
\*   MapNewView             onMapView, the newViews arm
\*   MapView                onMapView, centerViewOnOutput and startOpenTween
\*   ProgramExits           onExited deletes the newViews entry
\*   DestroyView            onDestroyView, startNormal when targetView matches
\*   OverviewPress          onCursorButton while inputModeOverview has no press
\*   OverviewRelease        inputModeOverview.CursorButtonReleased, then exit
\*   CursorAxis             onCursorAxis clears superTap
\*   KeyPress               onKeyboardKeyPressed, then KeyPressed or the seat
\*   KeyRelease             onKeyboardKeyReleased, then SuperTapped
\*   ScrimTweenDone         onFrame after tweenDuration, the scrim at its target
\*
\* The model starts after init has called startNormal. One view, which
\* is absent, floating, tiled, or hidden, and is an XDG toplevel or an
\* Xwayland surface. Two buttons, left and right. Two keys: Super and
\* Escape. Other keys are left out; holding one only stops a Super tap.
\* One client keeps the keyboard focus. A focus change sends that
\* client a leave and the next one an enter with the held keys, and
\* keyboardEnter empties takenKeys, so it can only rebalance a key
\* count; the model leaves it out.
\* The cursor is a hit target, not a coordinate. inView and prevEdges
\* are not state: CursorMoved writes them only to pick a cursor image.

EXTENDS Integers

Buttons == {"left", "right"}
Keys == {"super", "escape"}
MaxDelivered == 2

VARIABLES
  mode,         \* normal, move, border, menu, select, resize, new, overview
  view,         \* absent, floating, tiled, hidden
  pressed,      \* server.pressed, a record of booleans
  delivered,    \* press calls minus release calls, per button
  menuBtn,      \* button that inputModeMenu is waiting to release
  selectThen,   \* what inputModeSelectView runs on the chosen view
  resizing,     \* inputModeResize.resizing
  dragging,     \* inputModeNew.dragging
  started,      \* inputModeNew.started
  alive,        \* FALSE after the system menu logs out
  dim,          \* server.overviewScrim: off, in (fading to 1), on, out (fading to 0)
  superTap,     \* server.superTap
  keyDown,      \* keys that are physically down
  keyDelivered, \* KeyboardNotifyKey press calls minus release calls, per key
  keyTaken,     \* Keyboard.takenKeys: down keys whose press the overview took
  xwayland,     \* the view is an Xwayland surface, not an XDG toplevel
  boxPending    \* server.newViews holds a box for a program not yet mapped

vars == <<mode, view, pressed, delivered, menuBtn, selectThen, resizing,
          dragging, started, alive, dim, superTap, keyDown, keyDelivered, keyTaken,
          xwayland, boxPending>>

Down(b) == [pressed EXCEPT ![b] = TRUE]
Up(b) == [pressed EXCEPT ![b] = FALSE]
Plus(b) == [delivered EXCEPT ![b] = @ + 1]
Minus(b) == [delivered EXCEPT ![b] = @ - 1]

\* setInputMode. The scrim fades in when the mode becomes the overview
\* and out when it stops being the overview. Any other step leaves it.
ScrimAfter(m) ==
  CASE m = "overview" /\ mode # "overview" -> "in"
    [] m # "overview" /\ mode = "overview" -> "out"
    [] OTHER -> dim

\* Every mode field. Every step that changes the mode goes through
\* setInputMode.
Base(m, v, p, d, mb, st, rz, dr, sd, al) ==
  /\ mode' = m
  /\ view' = v
  /\ pressed' = p
  /\ delivered' = d
  /\ menuBtn' = mb
  /\ selectThen' = st
  /\ resizing' = rz
  /\ dragging' = dr
  /\ started' = sd
  /\ alive' = al
  /\ dim' = ScrimAfter(m)

\* A pointer step. A new press clears superTap in onCursorButton.
\* Keys, the view's kind, and the New box do not change.
Rest(m, v, p, d, mb, st, rz, dr, sd, al) ==
  /\ Base(m, v, p, d, mb, st, rz, dr, sd, al)
  /\ superTap' = IF \E b \in Buttons : p[b] /\ ~pressed[b] THEN FALSE ELSE superTap
  /\ UNCHANGED <<keyDown, keyDelivered, keyTaken, xwayland, boxPending>>

ToNormal(p, d, v) == Rest("normal", v, p, d, "none", "none", FALSE, FALSE, FALSE, TRUE)
ToMenu(p, d, btn) == Rest("menu", view, p, d, btn, "none", FALSE, FALSE, FALSE, TRUE)
ToMove(p, d) == Rest("move", view, p, d, "none", "none", FALSE, FALSE, FALSE, TRUE)
ToBorder(p, d) == Rest("border", view, p, d, "none", "none", FALSE, FALSE, FALSE, TRUE)
ToSelect(p, d, then) == Rest("select", view, p, d, "none", then, FALSE, FALSE, FALSE, TRUE)
ToResize(p, d, rz) == Rest("resize", view, p, d, "none", "none", rz, FALSE, FALSE, TRUE)
ToNew(p, d, dr, sd) == Rest("new", view, p, d, "none", "none", FALSE, dr, sd, TRUE)
Stay(p) == Rest(mode, view, p, delivered, menuBtn, selectThen, resizing, dragging, started, TRUE)
LogOut(p) == Rest("normal", view, p, delivered, "none", "none", FALSE, FALSE, FALSE, FALSE)

\* startOverview: setInputMode with the overview.
OverviewMode(p, d) == Base("overview", view, p, d, "none", "none", FALSE, FALSE, FALSE, TRUE)
ToOverview(p, d) ==
  /\ OverviewMode(p, d)
  /\ superTap' = IF \E b \in Buttons : p[b] /\ ~pressed[b] THEN FALSE ELSE superTap
  /\ UNCHANGED <<keyDown, keyDelivered, keyTaken, xwayland, boxPending>>

\* inputModeOverview.exit: startNormal.
ExitMode(p, v) == Base("normal", v, p, delivered, "none", "none", FALSE, FALSE, FALSE, TRUE)

AnyPressed == \E b \in Buttons : pressed[b]

Init ==
  /\ mode = "normal"
  /\ view \in {"absent", "floating", "tiled"}
  /\ pressed = [b \in Buttons |-> FALSE]
  /\ delivered = [b \in Buttons |-> 0]
  /\ menuBtn = "none"
  /\ selectThen = "none"
  /\ resizing = FALSE
  /\ dragging = FALSE
  /\ started = FALSE
  /\ alive = TRUE
  /\ dim = "off"
  /\ superTap = FALSE
  /\ keyDown = [k \in Keys |-> FALSE]
  /\ keyDelivered = [k \in Keys |-> 0]
  /\ keyTaken = [k \in Keys |-> FALSE]
  /\ xwayland \in BOOLEAN
  /\ boxPending = FALSE

\* inputModeNormal.CursorButtonPressed. The status bar is checked
\* before the surface under the cursor. Left opens the system menu,
\* right opens the main menu. Neither press is delivered.
NormalPressStatusBar(b) ==
  /\ alive /\ mode = "normal" /\ pressed[b] = FALSE
  /\ ToMenu(Down(b), delivered, b)

\* inputModeNormal.CursorButtonPressed. A layer surface always gets
\* the press. The mode stays normal.
NormalPressLayer(b) ==
  /\ alive /\ mode = "normal" /\ pressed[b] = FALSE
  /\ ToNormal(Down(b), Plus(b), view)

\* inputModeNormal.CursorButtonPressed. Nothing is under the cursor.
\* Right opens the main menu. Left stays in normal. No press is delivered.
NormalPressEmpty(b) ==
  /\ alive /\ mode = "normal" /\ pressed[b] = FALSE
  /\ IF b = "right"
     THEN ToMenu(Down(b), delivered, "right")
     ELSE ToNormal(Down(b), delivered, view)

\* inputModeNormal.CursorButtonPressed. The cursor is on the view and
\* not on its border, so the press is delivered and the mode stays.
NormalPressSurface(b) ==
  /\ alive /\ mode = "normal" /\ pressed[b] = FALSE
  /\ view \in {"floating", "tiled"}
  /\ ToNormal(Down(b), Plus(b), view)

\* inputModeNormal.CursorButtonPressed. Left on a floating border
\* starts a border resize. Left on a tiled border stays in normal.
\* Right starts a move. None of these deliver the press.
NormalPressBorder(b) ==
  /\ alive /\ mode = "normal" /\ pressed[b] = FALSE
  /\ view \in {"floating", "tiled"}
  /\ IF b = "left"
     THEN IF view = "floating"
          THEN ToBorder(Down(b), delivered)
          ELSE ToNormal(Down(b), delivered, view)
     ELSE ToMove(Down(b), delivered)

\* inputModeNormal.CursorButtonReleased. Every release is delivered.
NormalRelease(b) ==
  /\ alive /\ mode = "normal" /\ pressed[b] = TRUE
  /\ ToNormal(Up(b), Minus(b), view)

\* onCursorButton. inputModeMove has no CursorButtonPressed.
MovePress(b) ==
  /\ alive /\ mode = "move" /\ pressed[b] = FALSE
  /\ Stay(Down(b))

\* inputModeMove.CursorButtonReleased. The release is delivered, then
\* startNormal.
MoveRelease(b) ==
  /\ alive /\ mode = "move" /\ pressed[b] = TRUE
  /\ ToNormal(Up(b), Minus(b), view)

\* onCursorButton. inputModeBorderResize has no CursorButtonPressed.
BorderPress(b) ==
  /\ alive /\ mode = "border" /\ pressed[b] = FALSE
  /\ Stay(Down(b))

\* inputModeBorderResize.CursorButtonReleased. The release is
\* delivered, then startNormal.
BorderRelease(b) ==
  /\ alive /\ mode = "border" /\ pressed[b] = TRUE
  /\ ToNormal(Up(b), Minus(b), view)

\* onCursorButton. inputModeMenu has no CursorButtonPressed.
MenuPress(b) ==
  /\ alive /\ mode = "menu" /\ pressed[b] = FALSE
  /\ Stay(Down(b))

\* A main-menu choice. Select runs in the same release as startNormal.
\* Miss, New, Resize, Tile, Move, Close, Overview, or Hide.
MainChoice(p) ==
  \/ ToNormal(p, delivered, view)
  \/ ToNew(p, delivered, FALSE, FALSE)
  \/ ToSelect(p, delivered, "resize")
  \/ ToSelect(p, delivered, "tile")
  \/ ToSelect(p, delivered, "move")
  \/ ToSelect(p, delivered, "close")
  \/ ToOverview(p, delivered)
  \/ ToSelect(p, delivered, "hide")

\* A system-menu choice. Miss, or Log out, which terminates the loop.
SystemChoice(p) ==
  \/ ToNormal(p, delivered, view)
  \/ LogOut(p)

\* inputModeMenu.CursorButtonReleased. A different button is ignored.
\* The button that opened the menu closes it and runs Menu.Select.
\* No release is delivered.
MenuRelease(b) ==
  /\ alive /\ mode = "menu" /\ pressed[b] = TRUE
  /\ \/ /\ b # menuBtn
        /\ Stay(Up(b))
     \/ /\ b = menuBtn /\ menuBtn = "right"
        /\ MainChoice(Up(b))
     \/ /\ b = menuBtn /\ menuBtn = "left"
        /\ SystemChoice(Up(b))

\* The callback inputModeSelectView was given. The press is not delivered.
\* Close asks the client to close and does not destroy the view here.
HitView(p) ==
  \/ /\ selectThen = "resize"
     /\ ToResize(p, delivered, FALSE)
  \/ /\ selectThen = "move"
     /\ ToMove(p, delivered)
  \/ /\ selectThen = "tile"
     /\ ToNormal(p, delivered, IF view = "tiled" THEN "floating" ELSE "tiled")
  \/ /\ selectThen = "close"
     /\ ToNormal(p, delivered, view)
  \/ /\ selectThen = "hide"
     /\ ToNormal(p, delivered, "hidden")

\* inputModeSelectView.CursorButtonPressed. The start button is right.
\* A different button, or a miss, returns to normal. A hit runs the callback.
SelectPress(b) ==
  /\ alive /\ mode = "select" /\ pressed[b] = FALSE
  /\ \/ /\ b # "right"
        /\ ToNormal(Down(b), delivered, view)
     \/ /\ b = "right" /\ view \notin {"floating", "tiled"}
        /\ ToNormal(Down(b), delivered, view)
     \/ /\ b = "right" /\ view \in {"floating", "tiled"}
        /\ ToNormal(Down(b), delivered, view)
     \/ /\ b = "right" /\ view \in {"floating", "tiled"}
        /\ HitView(Down(b))

\* onCursorButton. inputModeSelectView has no CursorButtonReleased.
SelectRelease(b) ==
  /\ alive /\ mode = "select" /\ pressed[b] = TRUE
  /\ Stay(Up(b))

\* inputModeResize.CursorButtonPressed. Right starts the box.
\* Any other button returns to normal. The press is not delivered.
ResizePress(b) ==
  /\ alive /\ mode = "resize" /\ pressed[b] = FALSE
  /\ IF b = "right"
     THEN ToResize(Down(b), delivered, TRUE)
     ELSE ToNormal(Down(b), delivered, view)

\* inputModeResize.CursorButtonReleased. Once the box has started,
\* the release returns to normal and is not delivered. Before that,
\* the release is ignored.
ResizeRelease(b) ==
  /\ alive /\ mode = "resize" /\ pressed[b] = TRUE
  /\ IF resizing
     THEN ToNormal(Up(b), delivered, view)
     ELSE Stay(Up(b))

\* inputModeNew.CursorButtonPressed. Right starts the drag.
\* Any other button returns to normal. The press is not delivered.
NewPress(b) ==
  /\ alive /\ mode = "new" /\ pressed[b] = FALSE
  /\ IF b = "right"
     THEN ToNew(Down(b), delivered, TRUE, started)
     ELSE ToNormal(Down(b), delivered, view)

\* inputModeNew.CursorButtonReleased. A drag that has started returns
\* to normal. The release is not delivered. A release before the drag
\* is ignored.
NewRelease(b) ==
  /\ alive /\ mode = "new" /\ pressed[b] = TRUE
  /\ IF dragging
     THEN ToNormal(Up(b), delivered, view)
     ELSE Stay(Up(b))

\* inputModeResize.CursorMoved. The box is large enough, so
\* startBorderResizeFrom replaces the mode. A box that is still
\* too small leaves the state alone and is not a separate step.
ResizeDrag ==
  /\ alive /\ mode = "resize" /\ resizing
  /\ ToBorder(pressed, delivered)

\* inputModeNew.CursorMoved. The box is large enough, so exec starts
\* the program and stores the box in newViews, and started becomes
\* true. A box that is still too small leaves the state alone.
NewDrag ==
  /\ alive /\ mode = "new" /\ dragging /\ started = FALSE
  /\ Base("new", view, pressed, delivered, "none", "none", FALSE, TRUE, TRUE, TRUE)
  /\ boxPending' = TRUE
  /\ UNCHANGED <<superTap, keyDown, keyDelivered, keyTaken, xwayland>>

\* view.go, XDG OnRequestMove. The handler runs only while
\* len(pressed) > 0, then startMove. A request that is already in
\* move does not change the variables.
XdgRequestMove ==
  /\ alive /\ view # "absent" /\ ~xwayland /\ AnyPressed /\ mode # "move"
  /\ ToMove(pressed, delivered)

\* view.go, XDG OnRequestResize. The handler runs only while
\* len(pressed) > 0 and the view is not tiled, then startBorderResize.
\* A hidden view was untiled by hideView, so it can still ask.
XdgRequestResize ==
  /\ alive /\ view \in {"floating", "hidden"} /\ ~xwayland /\ AnyPressed /\ mode # "border"
  /\ ToBorder(pressed, delivered)

\* view.go, Xwayland OnRequestMove. A _NET_WM_MOVERESIZE move message
\* reaches it with no button check, here or in wlroots' xwm, then
\* startMove.
XwaylandRequestMove ==
  /\ alive /\ view # "absent" /\ xwayland /\ mode # "move"
  /\ ToMove(pressed, delivered)

\* view.go, Xwayland OnRequestResize. No button check. A view that is
\* not tiled calls startBorderResize.
XwaylandRequestResize ==
  /\ alive /\ view \in {"floating", "hidden"} /\ xwayland /\ mode # "border"
  /\ ToBorder(pressed, delivered)

\* onMapView, the newViews arm. The program that a New box started
\* maps its window. addView put it in server.views. With a button
\* still down, startBorderResizeFrom keeps resizing it. Otherwise
\* focusView, and the mode stays. Either way the box is deleted.
MapNewView ==
  /\ alive /\ boxPending /\ view = "absent"
  /\ IF AnyPressed
     THEN Base("border", "floating", pressed, delivered, "none", "none", FALSE, FALSE, FALSE, TRUE)
     ELSE Base(mode, "floating", pressed, delivered, menuBtn, selectThen, resizing, dragging, started, TRUE)
  /\ boxPending' = FALSE
  /\ UNCHANGED <<superTap, keyDown, keyDelivered, keyTaken>>
  /\ xwayland' \in BOOLEAN

\* onMapView for a window whose program has no box, which can happen
\* while another program's box is still waiting. The window is
\* centered and floats. The mode stays.
MapView ==
  /\ alive /\ view = "absent"
  /\ Base(mode, "floating", pressed, delivered, menuBtn, selectThen, resizing, dragging, started, TRUE)
  /\ UNCHANGED <<superTap, keyDown, keyDelivered, keyTaken, boxPending>>
  /\ xwayland' \in BOOLEAN

\* onExited. The program a box started has exited, and its entry in
\* newViews is deleted.
ProgramExits ==
  /\ alive /\ boxPending
  /\ boxPending' = FALSE
  /\ UNCHANGED <<mode, view, pressed, delivered, menuBtn, selectThen, resizing,
                 dragging, started, alive, dim, superTap, keyDown, keyDelivered, keyTaken, xwayland>>

\* onDestroyView. Move, border resize, and the resize box implement
\* TargetView, so destroying that view calls startNormal. Any other
\* mode keeps its mode and drops the view. The overview lays its slots
\* out again without the view and stays open.
DestroyView ==
  /\ alive /\ view # "absent"
  /\ IF mode \in {"move", "border", "resize"}
     THEN ToNormal(pressed, delivered, "absent")
     ELSE Rest(mode, "absent", pressed, delivered, menuBtn, selectThen,
               resizing, dragging, started, TRUE)

\* onCursorButton. inputModeOverview has no CursorButtonPressed.
OverviewPress(b) ==
  /\ alive /\ mode = "overview" /\ pressed[b] = FALSE
  /\ Stay(Down(b))

\* inputModeOverview.CursorButtonReleased, then exit. A miss, or a
\* visible window, leaves the view where it is: focusView only raises
\* it. A hidden window is unhidden before it is focused, and
\* unhideView puts it in the floating list. No release is delivered.
OverviewRelease(b) ==
  /\ alive /\ mode = "overview" /\ pressed[b] = TRUE
  /\ \/ ExitMode(Up(b), view)
     \/ /\ view = "hidden"
        /\ ExitMode(Up(b), "floating")
  /\ UNCHANGED <<superTap, keyDown, keyDelivered, keyTaken, xwayland, boxPending>>

\* onCursorAxis. A scroll clears superTap and goes to the seat.
CursorAxis ==
  /\ alive /\ superTap
  /\ superTap' = FALSE
  /\ UNCHANGED <<mode, view, pressed, delivered, menuBtn, selectThen, resizing,
                 dragging, started, alive, dim, keyDown, keyDelivered, keyTaken, xwayland, boxPending>>

\* onKeyboardKeyPressed. superTap is set when the key is Super, it is
\* the only key down, and no button is down. A mode that is a
\* KeyPresser, only the overview, takes the key: it goes in takenKeys
\* and the seat never sees the press. The overview leaves through exit
\* on Escape.
\* Otherwise handleKeyboardShortcut returns false and the seat gets
\* the press.
KeyPress(k) ==
  /\ alive /\ ~keyDown[k]
  /\ keyDown' = [keyDown EXCEPT ![k] = TRUE]
  /\ superTap' = (k = "super" /\ ~AnyPressed /\ \A o \in Keys \ {k} : ~keyDown[o])
  /\ IF mode = "overview"
     THEN /\ keyDelivered' = keyDelivered
          /\ keyTaken' = [keyTaken EXCEPT ![k] = TRUE]
          /\ IF k = "escape"
             THEN ExitMode(pressed, view)
             ELSE UNCHANGED <<mode, view, pressed, delivered, menuBtn, selectThen,
                              resizing, dragging, started, alive, dim>>
     ELSE /\ keyDelivered' = [keyDelivered EXCEPT ![k] = @ + 1]
          /\ keyTaken' = keyTaken
          /\ UNCHANGED <<mode, view, pressed, delivered, menuBtn, selectThen,
                         resizing, dragging, started, alive, dim>>
  /\ UNCHANGED <<xwayland, boxPending>>

\* onKeyboardKeyReleased. A taken key leaves takenKeys and the seat
\* does not get its release. Any other release goes to the seat. Then, if
\* superTap is still set and the key is Super, superTap clears and a
\* SuperTapper mode acts: normal calls startOverview, the overview
\* calls exit with no window picked.
KeyRelease(k) ==
  /\ alive /\ keyDown[k]
  /\ keyDown' = [keyDown EXCEPT ![k] = FALSE]
  /\ IF keyTaken[k]
     THEN /\ keyTaken' = [keyTaken EXCEPT ![k] = FALSE]
          /\ keyDelivered' = keyDelivered
     ELSE /\ keyTaken' = keyTaken
          /\ keyDelivered' = [keyDelivered EXCEPT ![k] = @ - 1]
  /\ IF superTap /\ k = "super"
     THEN /\ superTap' = FALSE
          /\ CASE mode = "normal" -> OverviewMode(pressed, delivered)
               [] mode = "overview" -> ExitMode(pressed, view)
               [] OTHER -> UNCHANGED <<mode, view, pressed, delivered, menuBtn, selectThen,
                                       resizing, dragging, started, alive, dim>>
     ELSE /\ superTap' = superTap
          /\ UNCHANGED <<mode, view, pressed, delivered, menuBtn, selectThen,
                         resizing, dragging, started, alive, dim>>
  /\ UNCHANGED <<xwayland, boxPending>>

\* onFrame, tweenDuration after startOverviewScrim. The scrim has
\* reached its target: fully on, or off.
ScrimTweenDone ==
  /\ dim \in {"in", "out"}
  /\ dim' = IF dim = "in" THEN "on" ELSE "off"
  /\ UNCHANGED <<mode, view, pressed, delivered, menuBtn, selectThen, resizing,
                 dragging, started, alive, superTap, keyDown, keyDelivered, keyTaken, xwayland, boxPending>>

\* The event loop has returned. Keeps a logged-out session from
\* looking like a deadlock.
Done ==
  /\ alive = FALSE
  /\ UNCHANGED vars

Next ==
  \/ \E b \in Buttons : NormalPressStatusBar(b)
  \/ \E b \in Buttons : NormalPressLayer(b)
  \/ \E b \in Buttons : NormalPressEmpty(b)
  \/ \E b \in Buttons : NormalPressSurface(b)
  \/ \E b \in Buttons : NormalPressBorder(b)
  \/ \E b \in Buttons : NormalRelease(b)
  \/ \E b \in Buttons : MovePress(b)
  \/ \E b \in Buttons : MoveRelease(b)
  \/ \E b \in Buttons : BorderPress(b)
  \/ \E b \in Buttons : BorderRelease(b)
  \/ \E b \in Buttons : MenuPress(b)
  \/ \E b \in Buttons : MenuRelease(b)
  \/ \E b \in Buttons : SelectPress(b)
  \/ \E b \in Buttons : SelectRelease(b)
  \/ \E b \in Buttons : ResizePress(b)
  \/ \E b \in Buttons : ResizeRelease(b)
  \/ \E b \in Buttons : NewPress(b)
  \/ \E b \in Buttons : NewRelease(b)
  \/ ResizeDrag
  \/ NewDrag
  \/ XdgRequestMove
  \/ XdgRequestResize
  \/ XwaylandRequestMove
  \/ XwaylandRequestResize
  \/ MapNewView
  \/ MapView
  \/ ProgramExits
  \/ DestroyView
  \/ \E b \in Buttons : OverviewPress(b)
  \/ \E b \in Buttons : OverviewRelease(b)
  \/ CursorAxis
  \/ \E k \in Keys : KeyPress(k)
  \/ \E k \in Keys : KeyRelease(k)
  \/ ScrimTweenDone
  \/ Done

Spec == Init /\ [][Next]_vars

\* A release call is paired with an earlier press call for that
\* button. The count is how many more press calls than release calls
\* kawa has made. It must not go negative.
ReleaseFollowsPress ==
  \A b \in Buttons : delivered[b] >= 0

\* The same for keys. wlroots sends every KeyboardNotifyKey call to the
\* focused client, so a negative count is a release the client sees
\* with no press.
KeyReleaseFollowsPress ==
  \A k \in Keys : keyDelivered[k] >= 0

\* The dim is on, or fading in, only while the overview is open. It
\* fading out after the overview closes is intended.
DimOnlyInOverview ==
  dim \in {"in", "on"} => mode = "overview"

\* The overview is never open without its dim.
OverviewIsDimmed ==
  mode = "overview" => dim \in {"in", "on"}

\* Stop exploring once two press calls for one button or key are still
\* unmatched, or once a release has already made a count negative.
\* The negative state is still checked.
DeliveredBound ==
  /\ \A b \in Buttons : delivered[b] \in 0..MaxDelivered
  /\ \A k \in Keys : keyDelivered[k] \in 0..MaxDelivered

====
