---- MODULE NewWindow ----
\* The box recorded for a program started from New, the goroutine that
\* waits for it to exit, and the event loop that applies or drops the box.
\*
\* Code, one action per indivisible step:
\*   PressRight     onCursorButton records the right button, then
\*                  inputModeNew.CursorButtonPressed begins the drag.
\*   Nudge          inputModeNew.CursorMoved updates the rect and returns
\*                  while it is under MinWidth or MinHeight, before exec.
\*   MoveLarge      inputModeNew.CursorMoved once the rect is large enough.
\*                  The first such move calls Server.exec, which stores
\*                  newViews[pid] as a pointer at the drag rect and starts
\*                  the waiter. started is set before CursorMoved returns.
\*   Release        onCursorButton clears the button, then
\*                  inputModeNew.CursorButtonReleased calls startNormal.
\*                  The mode is replaced, so the box stops following the drag.
\*   ProcessExits   the goroutine inside exec waits, then writes the pid.
\*                  It does not touch newViews.
\*   OnExited       Server.onExited drains the pipe and deletes each pid.
\*   ResizeRead     resizeNewView, from addView and from the XDG initial
\*                  commit. It reads the box and does not delete it.
\*   Map            onMapView deletes the box and applies it, at most once
\*                  per pid. While a button is still down it replaces the
\*                  mode with startBorderResizeFrom.
\*
\* The model starts after startNew has installed inputModeNew and init has
\* created the exit pipe. A 4-byte write is atomic and a read delivers a
\* whole pid, so the pipe is a queue of pids. The event loop does not run
\* again until exec and CursorMoved return, so the store happens before
\* any dequeue of that pid.

EXTENDS Integers, Sequences

\* Pid 1 is the program the first exec stores. Pid 2 exists so a second
\* exec has somewhere to put a box. Two moves, two reads, and two maps
\* are bounds. Further repeats only update the rect or find the box gone.
Pids == 1..2

VARIABLES
  mode,       \* "new" while inputModeNew is current, otherwise "replaced"
  dragging,   \* inputModeNew.dragging
  started,    \* inputModeNew.started
  buttonDown, \* the right button is in server.pressed
  moves,      \* large CursorMoved calls so far
  nudged,     \* a small CursorMoved has happened
  reads,      \* resizeNewView calls so far
  mapsDone,   \* onMapView calls for the first program
  execCount,  \* times this drag called exec and stored a box
  box,        \* "absent", "shared" with the drag, or "frozen" after the mode ends
  waiter,     \* "idle", "running", or "exited" (the pid is in the pipe or already read)
  queue,      \* pids written and not yet read, in write order
  exitDone,   \* onExited has dequeued this pid
  applied,    \* times onMapView applied this pid's box
  appliedAfterExit

vars == <<mode, dragging, started, buttonDown, moves, nudged, reads, mapsDone,
          execCount, box, waiter, queue, exitDone, applied, appliedAfterExit>>

\* A shared box is the drag rect. Replacing the mode stops motion from
\* updating it, which freezes the rect the pointer still names.
Freeze(b) == [p \in Pids |-> IF b[p] = "shared" THEN "frozen" ELSE b[p]]

InQueue(p) == \E i \in DOMAIN queue : queue[i] = p

Init ==
  /\ mode = "new"
  /\ dragging = FALSE
  /\ started = FALSE
  /\ buttonDown = FALSE
  /\ moves = 0
  /\ nudged = FALSE
  /\ reads = 0
  /\ mapsDone = 0
  /\ execCount = 0
  /\ box = [p \in Pids |-> "absent"]
  /\ waiter = [p \in Pids |-> "idle"]
  /\ queue = <<>>
  /\ exitDone = [p \in Pids |-> FALSE]
  /\ applied = [p \in Pids |-> 0]
  /\ appliedAfterExit = [p \in Pids |-> FALSE]

\* onCursorButton, then inputModeNew.CursorButtonPressed for the right button.
PressRight ==
  /\ mode = "new"
  /\ ~dragging
  /\ dragging' = TRUE
  /\ buttonDown' = TRUE
  /\ UNCHANGED <<mode, started, moves, nudged, reads, mapsDone, execCount,
                 box, waiter, queue, exitDone, applied, appliedAfterExit>>

\* inputModeNew.CursorMoved, the early return. The rect moves. exec does not.
Nudge ==
  /\ mode = "new"
  /\ dragging
  /\ ~nudged
  /\ nudged' = TRUE
  /\ UNCHANGED <<mode, dragging, started, buttonDown, moves, reads, mapsDone,
                 execCount, box, waiter, queue, exitDone, applied, appliedAfterExit>>

\* inputModeNew.CursorMoved once the rect is at least MinWidth by MinHeight.
\* Server.exec stores one pid and returns. started is set in the same step.
MoveLarge ==
  /\ mode = "new"
  /\ dragging
  /\ moves < 2
  /\ \/ /\ started
        /\ moves' = moves + 1
        /\ UNCHANGED <<mode, dragging, started, buttonDown, nudged, reads,
                       mapsDone, execCount, box, waiter, queue, exitDone,
                       applied, appliedAfterExit>>
     \/ /\ ~started
        /\ execCount < 2
        /\ moves' = moves + 1
        /\ started' = TRUE
        /\ execCount' = execCount + 1
        /\ box' = [box EXCEPT ![execCount + 1] = "shared"]
        /\ waiter' = [waiter EXCEPT ![execCount + 1] = "running"]
        /\ UNCHANGED <<mode, dragging, buttonDown, nudged, reads, mapsDone,
                       queue, exitDone, applied, appliedAfterExit>>

\* onCursorButton clears pressed, then CursorButtonReleased calls startNormal.
Release ==
  /\ mode = "new"
  /\ dragging
  /\ buttonDown
  /\ buttonDown' = FALSE
  /\ mode' = "replaced"
  /\ box' = Freeze(box)
  /\ UNCHANGED <<dragging, started, moves, nudged, reads, mapsDone, execCount,
                 waiter, queue, exitDone, applied, appliedAfterExit>>

\* The goroutine in exec. Wait then Write. The box stays where the event
\* loop left it.
ProcessExits ==
  \E p \in Pids :
    /\ waiter[p] = "running"
    /\ waiter' = [waiter EXCEPT ![p] = "exited"]
    /\ queue' = Append(queue, p)
    /\ UNCHANGED <<mode, dragging, started, buttonDown, moves, nudged, reads,
                   mapsDone, execCount, box, exitDone, applied, appliedAfterExit>>

\* Server.onExited. One callback drains every pid that is already queued.
OnExited ==
  /\ queue /= <<>>
  /\ queue' = <<>>
  /\ box' = [p \in Pids |-> IF InQueue(p) THEN "absent" ELSE box[p]]
  /\ exitDone' = [p \in Pids |-> exitDone[p] \/ InQueue(p)]
  /\ UNCHANGED <<mode, dragging, started, buttonDown, moves, nudged, reads,
                 mapsDone, execCount, waiter, applied, appliedAfterExit>>

\* resizeNewView. A view exists only after exec. Both call sites run before
\* the first map. The box is unchanged.
ResizeRead ==
  /\ execCount >= 1
  /\ reads < 2
  /\ mapsDone = 0
  /\ reads' = reads + 1
  /\ UNCHANGED <<mode, dragging, started, buttonDown, moves, nudged, mapsDone,
                 execCount, box, waiter, queue, exitDone, applied, appliedAfterExit>>

\* onMapView for the first program. The second call is the one that must
\* find the box already gone.
Map ==
  /\ reads >= 1
  /\ mapsDone < 2
  /\ mapsDone' = mapsDone + 1
  /\ \/ /\ box[1] = "absent"
        /\ UNCHANGED <<mode, dragging, started, buttonDown, moves, nudged,
                       reads, execCount, box, waiter, queue, exitDone,
                       applied, appliedAfterExit>>
     \/ /\ box[1] /= "absent"
        /\ buttonDown
        /\ mode' = "replaced"
        /\ box' = [Freeze(box) EXCEPT ![1] = "absent"]
        /\ applied' = [applied EXCEPT ![1] = applied[1] + 1]
        /\ appliedAfterExit' = [appliedAfterExit EXCEPT ![1] =
             exitDone[1] \/ appliedAfterExit[1]]
        /\ UNCHANGED <<dragging, started, buttonDown, moves, nudged, reads,
                       execCount, waiter, queue, exitDone>>
     \/ /\ box[1] /= "absent"
        /\ ~buttonDown
        /\ box' = [box EXCEPT ![1] = "absent"]
        /\ applied' = [applied EXCEPT ![1] = applied[1] + 1]
        /\ appliedAfterExit' = [appliedAfterExit EXCEPT ![1] =
             exitDone[1] \/ appliedAfterExit[1]]
        /\ UNCHANGED <<mode, dragging, started, buttonDown, moves, nudged,
                       reads, execCount, waiter, queue, exitDone>>

Next ==
  \/ PressRight
  \/ Nudge
  \/ MoveLarge
  \/ Release
  \/ ProcessExits
  \/ OnExited
  \/ ResizeRead
  \/ Map

Spec == Init /\ [][Next]_vars

\* Each pid's box is consumed by at most one map, an exit dequeued on the
\* event loop drops that box if map has not consumed it, and one drag calls
\* exec at most once. A map that runs after that dequeue does not apply it.
NewWindowBox ==
  /\ execCount <= 1
  /\ \A p \in Pids :
       /\ applied[p] <= 1
       /\ ~appliedAfterExit[p]
       /\ (exitDone[p] => box[p] = "absent")

====
