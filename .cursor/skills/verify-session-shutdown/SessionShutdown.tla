---- MODULE SessionShutdown ----
\* Cancel-versus-teardown for kawa's event loop.
\*
\* Code, one action per indivisible step:
\*   ContextCancels     context.Context passed to Server.Run becomes done.
\*   CallbackStarts     context.AfterFunc starts the callback (kawa.go Run).
\*   CallbackWrites     the callback writes one byte to the cancel pipe, then
\*                      closes the wrote channel (kawa.go Run).
\*   EventLoopStarts    display.Run begins (kawa.go Run).
\*   CancelEndsLoop     onCanceled reads the byte and Terminate returns Run
\*                      (kawa.go onCanceled, shutdown).
\*   UserLogsOut        the system menu calls shutdown while the loop runs
\*                      (kawa.go onSystemMenuLogOut via shutdown).
\*   WaitForCallback    the defer after Run stops the callback, or blocks
\*                      until wrote is closed (kawa.go Run).
\*   ClosePipe          teardown's release closes the pipe (kawa.go teardown,
\*                      release, pipe.go close).
\*
\* The model starts after init has created the pipe and Run has registered
\* AfterFunc. It leaves out Xwayland, client destruction, and the OS-thread
\* lock. Those happen around the pipe race and do not change it.

EXTENDS Integers

VARIABLES ctx, callback, pipe, loop, byte, waited
vars == <<ctx, callback, pipe, loop, byte, waited>>

Init ==
  /\ ctx = "open"
  /\ callback = "idle"
  /\ pipe = "open"
  /\ loop = "notStarted"
  /\ byte = "none"
  /\ waited = FALSE

ContextCancels ==
  /\ ctx = "open"
  /\ ctx' = "done"
  /\ UNCHANGED <<callback, pipe, loop, byte, waited>>

\* AfterFunc starts the callback only while the wait defer has not stopped it.
\* stop and start are mutually exclusive, matching context.AfterFunc.
CallbackStarts ==
  /\ ctx = "done"
  /\ callback = "idle"
  /\ waited = FALSE
  /\ callback' = "running"
  /\ UNCHANGED <<ctx, pipe, loop, byte, waited>>

\* The write runs only while the pipe is still open. The wait defer is what
\* keeps teardown from closing it first.
CallbackWrites ==
  /\ callback = "running"
  /\ pipe = "open"
  /\ callback' = "finished"
  /\ byte' = "queued"
  /\ UNCHANGED <<ctx, pipe, loop, waited>>

EventLoopStarts ==
  /\ loop = "notStarted"
  /\ loop' = "running"
  /\ UNCHANGED <<ctx, callback, pipe, byte, waited>>

CancelEndsLoop ==
  /\ loop = "running"
  /\ byte = "queued"
  /\ byte' = "read"
  /\ loop' = "exited"
  /\ UNCHANGED <<ctx, callback, pipe, waited>>

UserLogsOut ==
  /\ loop = "running"
  /\ loop' = "exited"
  /\ UNCHANGED <<ctx, callback, pipe, byte, waited>>

\* stopCancel returns true only when the callback has not started. Otherwise
\* Run blocks until the callback closes wrote.
WaitForCallback ==
  /\ loop = "exited"
  /\ waited = FALSE
  /\ \/ /\ callback = "idle"
        /\ callback' = "stopped"
        /\ waited' = TRUE
        /\ UNCHANGED <<ctx, pipe, loop, byte>>
     \/ /\ callback \in {"finished", "stopped"}
        /\ waited' = TRUE
        /\ UNCHANGED <<ctx, callback, pipe, loop, byte>>

ClosePipe ==
  /\ waited = TRUE
  /\ pipe = "open"
  /\ pipe' = "closed"
  /\ UNCHANGED <<ctx, callback, loop, byte, waited>>

\* End state. Keeps TLC from treating a finished teardown as deadlock.
Done ==
  /\ pipe = "closed"
  /\ UNCHANGED vars

Next ==
  \/ ContextCancels
  \/ CallbackStarts
  \/ CallbackWrites
  \/ EventLoopStarts
  \/ CancelEndsLoop
  \/ UserLogsOut
  \/ WaitForCallback
  \/ ClosePipe
  \/ Done

Spec == Init /\ [][Next]_vars

\* Teardown does not close the cancel pipe until the callback has finished
\* its write, or until the wait defer has stopped the callback so it will
\* not write.
CancelWriteFinishesBeforeClose ==
  pipe = "closed" => callback \in {"finished", "stopped"}

====
