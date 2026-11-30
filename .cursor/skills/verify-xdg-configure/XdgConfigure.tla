---- MODULE XdgConfigure ----
\* XDG toplevel size serial handshake for one viewSurfaceXDG.
\*
\* Code, one action per indivisible step:
\*   Resize         viewSurfaceXDG.Resize. Layout, addView, and the
\*                  other resize callers use this between commits.
\*   InitialCommit  addXDGToplevel's OnCommit when InitialCommit is
\*                  true. It clears sizeSerial and hasPending, then
\*                  calls Resize once (resizeNewView, or Resize(0, 0)).
\*   LaterCommit    addXDGToplevel's OnCommit when InitialCommit is
\*                  false and the surface stays initialized. It calls
\*                  onCommit. The committed configure serial is already
\*                  current when the handler runs.
\*   UnmapCommit    addXDGToplevel's OnCommit for a null buffer commit.
\*                  wlroots has already set Initialized false and
\*                  dropped the configure list. InitialCommit is false,
\*                  so the handler calls onCommit. Resize then returns
\*                  without sending because the surface is not initialized.
\*
\* Decoration's one shot setMode in onNewToplevelDecoration is a
\* different configure path. It is not this handshake and is not here.
\*
\* SetSize assumption. wl_display_next_serial starts at 0, so the first
\* value it returns is 1. It returns 0 only after a full uint32 wrap.
\* This model issues serials 1 through MaxSerial and then stops, so
\* SetSize returns a fresh non zero serial the client has not acked.
\* It does not return 0 and it does not reuse a serial. Nothing else
\* in this model schedules a configure, so schedule_configure is not
\* batching an earlier idle onto the same serial.
\*
\* caughtUp in surface.go is sizeSerial == 0, or else
\* int32(uint32(clientSerial - sizeSerial)) >= 0. MaxSerial is 4, well
\* below 2^31. For two values in 0..MaxSerial the uint32 difference is
\* >= 2^31 only when clientSerial < sizeSerial, and that conversion is
\* a negative int32. Inside this bound the test is clientSerial >=
\* sizeSerial. A forward gap of 2^31 cannot occur here, so a wrap of
\* that signed window is out of scope. Other clients burning display
\* serials are out of scope for the same reason.

EXTENDS Integers

MaxSerial == 4
Sizes == {1, 2}

VARIABLES
  initialized,
  sizeSerial,
  hasPending,
  pendingSize,
  clientSerial,
  unacked,
  nextSerial,
  wanted,
  shown

vars == <<initialized, sizeSerial, hasPending, pendingSize, clientSerial,
          unacked, nextSerial, wanted, shown>>

\* sizeSerial 0 means no size configure is recorded. Otherwise the
\* client has acked it when its committed configure serial is that
\* serial or a later one inside the bound above.
CaughtUp ==
  \/ sizeSerial = 0
  \/ clientSerial >= sizeSerial

Init ==
  /\ initialized = FALSE
  /\ sizeSerial = 0
  /\ hasPending = FALSE
  /\ pendingSize = 0
  /\ clientSerial = 0
  /\ unacked = 0
  /\ nextSerial = 1
  /\ wanted = 0
  /\ shown = 0

\* viewSurfaceXDG.Resize. Before initialization the call returns and
\* does not store. While the client is behind, the size is stored and
\* SetSize is not called. Once the client has caught up, SetSize runs
\* and hasPending is cleared. The pending struct is left as it was on
\* the send path, matching the Go.
Resize ==
  \E sz \in Sizes :
    \/ /\ ~initialized
       /\ UNCHANGED vars
    \/ /\ initialized
       /\ ~CaughtUp
       /\ pendingSize' = sz
       /\ hasPending' = TRUE
       /\ wanted' = sz
       /\ UNCHANGED <<initialized, sizeSerial, clientSerial, unacked, nextSerial, shown>>
    \/ /\ initialized
       /\ CaughtUp
       /\ nextSerial <= MaxSerial
       /\ wanted' = sz
       /\ sizeSerial' = nextSerial
       /\ shown' = sz
       /\ hasPending' = FALSE
       /\ nextSerial' = nextSerial + 1
       /\ unacked' = IF (sizeSerial # 0 /\ clientSerial < sizeSerial)
                      THEN unacked + 1
                      ELSE 1
       /\ UNCHANGED <<initialized, pendingSize, clientSerial>>

\* The clear and the following Resize are one callback. The clear
\* drops a stale serial before Resize decides, so the first configure
\* of this life is sent. The old pending flag is cleared and is not
\* what gets sent. resizeNewView and Resize(0, 0) are the same send.
InitialCommit ==
  /\ ~initialized
  /\ nextSerial <= MaxSerial
  /\ \E sz \in Sizes :
       /\ initialized' = TRUE
       /\ sizeSerial' = nextSerial
       /\ hasPending' = FALSE
       /\ wanted' = sz
       /\ shown' = sz
       /\ nextSerial' = nextSerial + 1
       /\ unacked' = 1
       /\ UNCHANGED <<pendingSize, clientSerial>>

\* onCommit sends the stored size only when hasPending and caughtUp.
\* An ack is visible in the same step, because Current().ConfigureSerial
\* is updated before the commit signal.
LaterCommit ==
  /\ initialized
  /\ \/ /\ ~CaughtUp
        /\ clientSerial' = sizeSerial
        /\ \/ /\ hasPending
              /\ nextSerial <= MaxSerial
              /\ shown' = pendingSize
              /\ hasPending' = FALSE
              /\ sizeSerial' = nextSerial
              /\ nextSerial' = nextSerial + 1
              /\ unacked' = 1
              /\ UNCHANGED <<initialized, pendingSize, wanted>>
           \/ /\ ~hasPending
              /\ unacked' = 0
              /\ UNCHANGED <<initialized, sizeSerial, hasPending, pendingSize,
                             nextSerial, wanted, shown>>
     \/ /\ CaughtUp
        /\ hasPending
        /\ nextSerial <= MaxSerial
        /\ shown' = pendingSize
        /\ hasPending' = FALSE
        /\ sizeSerial' = nextSerial
        /\ nextSerial' = nextSerial + 1
        /\ unacked' = 1
        /\ UNCHANGED <<initialized, pendingSize, clientSerial, wanted>>

\* The configure list is gone, so the old serial can no longer be
\* acked after this step unless the ack rode on this same commit.
\* kawa does not clear sizeSerial or hasPending here. onCommit cannot
\* send, because Resize sees that the surface is not initialized.
UnmapCommit ==
  /\ initialized
  /\ initialized' = FALSE
  /\ shown' = 0
  /\ \/ /\ ~CaughtUp
        /\ clientSerial' = sizeSerial
        /\ unacked' = 0
        /\ UNCHANGED <<sizeSerial, hasPending, pendingSize, nextSerial, wanted>>
     \/ /\ UNCHANGED <<sizeSerial, hasPending, pendingSize, clientSerial,
                       unacked, nextSerial, wanted>>

Next ==
  \/ Resize
  \/ InitialCommit
  \/ LaterCommit
  \/ UnmapCommit

Spec == Init /\ [][Next]_vars

\* The promise, as one state predicate.
\*   unacked <= 1
\*     a newer size is not sent while the last size configure is unacked.
\*   shown = 0 whenever the surface is not initialized
\*     Resize before initialization sends nothing, and an unmap drops
\*     the live configure.
\*   shown # 0 whenever the surface is initialized
\*     the initial commit's clear lets the first configure out, so a
\*     stale serial does not leave the new life with nothing sent.
\*   wanted = shown when nothing is stored
\*     the size that was requested is the size that was sent.
\*   a stored size matches the request and the client is not caught up
\*     after the ack commit the stored size has been sent, so it is
\*     not still pending. While the client is behind, the newer size
\*     is the one in pending.
SizeConfigureHandshake ==
  /\ unacked <= 1
  /\ (~initialized => shown = 0)
  /\ (initialized => shown # 0)
  /\ (initialized /\ ~hasPending => wanted = shown)
  /\ (initialized /\ hasPending => wanted = pendingSize /\ ~CaughtUp)

====
