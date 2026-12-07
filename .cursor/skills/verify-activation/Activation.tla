---- MODULE Activation ----
\* Who may take the keyboard through xdg-activation, and what a request
\* remembers when the window is not mapped yet.
\*
\* deedles.dev/wlr CreateToken calls wlr_xdg_activation_token_v1_create
\* and returns. OnNewToken only listens for events.new_token. In wlroots
\* 0.20.2 that signal is emitted from the client commit path
\* (token_handle_commit), not from wlr_xdg_activation_token_v1_create.
\* A token kawa creates and a token a client commits are separate paths.
\* There is no second trackActivationToken that replaces the trusted entry.
\*
\* Code, one action per indivisible step:
\*   ExecProgram         server.exec calls newActivationToken, then
\*                       trackActivationToken with trusted set, then
\*                       records newViews (server.go exec).
\*   ClientNewToken      OnNewToken calls trackActivationToken with
\*                       hadFocus from surfaceHasFocus (activation.go).
\*   RequestActivate     onRequestActivate, including activationAllowed,
\*                       setViewAttention, activateView, and focusView
\*                       (activation.go, view.go).
\*   MapView             onMapView consumes activateOnMap. The newViews
\*                       branch returns early. A drag calls
\*                       startBorderResizeFrom, which calls focusView.
\*                       Otherwise the branch calls focusView itself
\*                       (view.go).
\*   ProgramExits        onExited deletes newViews (server.go).
\*   PointerDown         onCursorButton records a pressed button (input.go).
\*   PointerUp           onCursorButton forgets it (input.go).
\*   PointerFocusesView  inputModeNormal.CursorButtonPressed calls
\*                       focusView on this window (mode.go). So does
\*                       inputModeOverview.exit (overview.go).
\*   PointerFocusesAway  the seat's focused surface leaves this window.
\*                       surfaceHasFocus reads that.
\*   ExclusiveLayerOn    focusLayer runs because exclusiveLayer() is set.
\*                       The model keeps a boolean, not a layer list
\*                       (layers.go, view.go focusView).
\*   ExclusiveLayerOff   restoreFocus runs once that boolean is clear
\*                       (layers.go).
\*
\* One window, one compositor token, one client token, one other surface.
\* The view is not hidden, so activateView calls focusView. One output
\* exists, so onMapView does not take the empty-output return. The
\* token surface is the window or that other surface, not a popup.
\* CreateToken returns a valid token. The model starts after the
\* toplevel exists, so viewForMainSurface finds it.

VARIABLES
  keyboard, exclusive, prevFocus,
  mapped, activateOnMap, attention,
  newViews, pressed,
  compositorMade, compositor,
  clientMade, client, clientSeat, clientSurface, clientHadFocus,
  grant, grantOK, storedOK, everStored,
  gotKeyboard, deferred, newViewMapped,
  lastToken, lastAllowed, lastOutcome,
  denialMissedAttention, focusedFromDenial

vars == <<
  keyboard, exclusive, prevFocus,
  mapped, activateOnMap, attention,
  newViews, pressed,
  compositorMade, compositor,
  clientMade, client, clientSeat, clientSurface, clientHadFocus,
  grant, grantOK, storedOK, everStored,
  gotKeyboard, deferred, newViewMapped,
  lastToken, lastAllowed, lastOutcome,
  denialMissedAttention, focusedFromDenial
>>

\* SurfaceHasFocus is surfaceHasFocus for this one window and one other
\* surface. An invalid surface does not have the keyboard.
SurfaceHasFocus(surface) ==
  \/ /\ surface = "view"
     /\ keyboard = "view"
  \/ /\ surface = "other"
     /\ keyboard = "other"

\* What the promise allows. A compositor token is trusted. A client
\* token needs a seat, and the surface had the keyboard when the token
\* was made or has it now.
TokenOK(which) ==
  IF which = "compositor"
  THEN TRUE
  ELSE clientSeat /\ (clientHadFocus \/ SurfaceHasFocus(clientSurface))

\* What activationAllowed returns. Scratch: set CompositorAllowed to
\* FALSE. That is newActivationToken's token falling through to the
\* seat check, which fails because CreateToken sets no seat.
CompositorAllowed == TRUE

ClientAllowed ==
  clientSeat /\ (clientHadFocus \/ SurfaceHasFocus(clientSurface))

ActivationAllowed(which) ==
  IF which = "compositor" THEN CompositorAllowed ELSE ClientAllowed

Init ==
  /\ keyboard = "none"
  /\ exclusive = FALSE
  /\ prevFocus = FALSE
  /\ mapped = FALSE
  /\ activateOnMap = FALSE
  /\ attention = FALSE
  /\ newViews = FALSE
  /\ pressed = FALSE
  /\ compositorMade = FALSE
  /\ compositor = FALSE
  /\ clientMade = FALSE
  /\ client = FALSE
  /\ clientSeat = FALSE
  /\ clientSurface = "none"
  /\ clientHadFocus = FALSE
  /\ grant = "none"
  /\ grantOK = TRUE
  /\ storedOK = TRUE
  /\ everStored = FALSE
  /\ gotKeyboard = FALSE
  /\ deferred = FALSE
  /\ newViewMapped = FALSE
  /\ lastToken = "none"
  /\ lastAllowed = TRUE
  /\ lastOutcome = "none"
  /\ denialMissedAttention = FALSE
  /\ focusedFromDenial = FALSE

\* newActivationToken. CreateToken does not run OnNewToken, so this is
\* the only trackActivationToken for the compositor token.
ExecProgram ==
  /\ ~compositorMade
  /\ ~mapped
  /\ compositorMade' = TRUE
  /\ compositor' = TRUE
  /\ newViews' = TRUE
  /\ UNCHANGED <<
       keyboard, exclusive, prevFocus,
       mapped, activateOnMap, attention,
       pressed,
       clientMade, client, clientSeat, clientSurface, clientHadFocus,
       grant, grantOK, storedOK, everStored,
       gotKeyboard, deferred, newViewMapped,
       lastToken, lastAllowed, lastOutcome,
       denialMissedAttention, focusedFromDenial
     >>

\* OnNewToken. Not used for a token made with CreateToken.
ClientNewToken ==
  /\ ~clientMade
  /\ \E seat \in BOOLEAN, surface \in {"none", "view", "other"}:
       /\ clientMade' = TRUE
       /\ client' = TRUE
       /\ clientSeat' = seat
       /\ clientSurface' = surface
       /\ clientHadFocus' = SurfaceHasFocus(surface)
       /\ UNCHANGED <<
            keyboard, exclusive, prevFocus,
            mapped, activateOnMap, attention,
            newViews, pressed,
            compositorMade, compositor,
            grant, grantOK, storedOK, everStored,
            gotKeyboard, deferred, newViewMapped,
            lastToken, lastAllowed, lastOutcome,
            denialMissedAttention, focusedFromDenial
          >>

\* focusView when activateView or onMapView calls it. reason is
\* "activation" or "newWindow". ok is TokenOK for an activation, TRUE
\* for kawa's own new-window focus. While exclusiveLayer() is set the
\* window is remembered and does not take the keyboard.
FocusResult(reason, ok) ==
  /\ grant' = reason
  /\ grantOK' = ok
  /\ IF exclusive
     THEN /\ prevFocus' = TRUE
          /\ deferred' = TRUE
          /\ keyboard' = keyboard
          /\ attention' = attention
          /\ gotKeyboard' = gotKeyboard
          /\ lastOutcome' = "deferred"
     ELSE /\ keyboard' = "view"
          /\ gotKeyboard' = TRUE
          /\ attention' = FALSE
          /\ prevFocus' = prevFocus
          /\ deferred' = deferred
          /\ lastOutcome' = "focused"

\* Already focused and not hidden. activationAllowed is not called.
\* wlroots still destroys the token after the callback.
IgnoreRequest(which) ==
  /\ keyboard = "view"
  /\ IF which = "compositor"
     THEN /\ compositor' = FALSE
          /\ UNCHANGED client
     ELSE /\ client' = FALSE
          /\ UNCHANGED compositor
  /\ lastOutcome' = "ignored"
  /\ UNCHANGED <<
       keyboard, exclusive, prevFocus,
       mapped, activateOnMap, attention,
       newViews, pressed,
       compositorMade,
       clientMade, clientSeat, clientSurface, clientHadFocus,
       grant, grantOK, storedOK, everStored,
       gotKeyboard, deferred, newViewMapped,
       lastToken, lastAllowed,
       denialMissedAttention, focusedFromDenial
     >>

\* The window is not mapped. The allow is stored once, with OR.
\* Attention is the opposite of that stored allow. A denial that leaves
\* an earlier allow in place keeps attention clear, because the window
\* will take the keyboard on map. That is onRequestActivate.
StoreRequest(which) ==
  /\ ~mapped
  /\ keyboard # "view"
  /\ LET allowed == ActivationAllowed(which)
         kept == (activateOnMap \/ allowed)
     IN /\ activateOnMap' = kept
        /\ attention' = ~kept
        /\ storedOK' = IF (~activateOnMap /\ allowed) THEN TokenOK(which) ELSE storedOK
        /\ everStored' = (everStored \/ allowed)
        /\ lastToken' = which
        /\ lastAllowed' = allowed
        /\ lastOutcome' = IF ~allowed THEN "denied" ELSE "stored"
        /\ denialMissedAttention' = denialMissedAttention
        \* keyboard stays put, so a stored request cannot be what focuses.
        /\ focusedFromDenial' = focusedFromDenial
        /\ keyboard' = keyboard
        /\ IF which = "compositor"
           THEN /\ compositor' = FALSE
                /\ UNCHANGED client
           ELSE /\ client' = FALSE
                /\ UNCHANGED compositor
        /\ UNCHANGED <<
             exclusive, prevFocus,
             mapped,
             newViews, pressed,
             compositorMade,
             clientMade, clientSeat, clientSurface, clientHadFocus,
             grant, grantOK,
             gotKeyboard, deferred, newViewMapped
           >>

\* The window is mapped. A denial sets attention and does not focus.
\* An allow calls activateView, which calls focusView.
DecideMapped(which) ==
  /\ mapped
  /\ keyboard # "view"
  /\ LET allowed == ActivationAllowed(which)
     IN /\ lastToken' = which
        /\ lastAllowed' = allowed
        /\ IF which = "compositor"
           THEN /\ compositor' = FALSE
                /\ UNCHANGED client
           ELSE /\ client' = FALSE
                /\ UNCHANGED compositor
        /\ IF allowed
           THEN /\ FocusResult("activation", TokenOK(which))
                /\ denialMissedAttention' = denialMissedAttention
                /\ focusedFromDenial' = focusedFromDenial
           ELSE /\ attention' = TRUE
                /\ lastOutcome' = "denied"
                /\ denialMissedAttention' = denialMissedAttention
                /\ focusedFromDenial' = focusedFromDenial
                /\ UNCHANGED <<keyboard, prevFocus, grant, grantOK, gotKeyboard, deferred>>
        /\ UNCHANGED <<
             exclusive,
             mapped, activateOnMap,
             newViews, pressed,
             compositorMade,
             clientMade, clientSeat, clientSurface, clientHadFocus,
             storedOK, everStored,
             newViewMapped
           >>

\* onRequestActivate. The token in the request is one that is still live.
RequestActivate ==
  \E which \in {"compositor", "client"}:
    /\ IF which = "compositor" THEN compositor ELSE client
    /\ \/ IgnoreRequest(which)
       \/ StoreRequest(which)
       \/ DecideMapped(which)

\* onMapView. activateOnMap is cleared once, before the branch.
\* newViews returns early. Both of its arms call focusView: the drag
\* arm through startBorderResizeFrom, the other arm directly.
MapView ==
  /\ ~mapped
  /\ mapped' = TRUE
  /\ LET wasStore == activateOnMap
         wasNew == newViews
     IN /\ activateOnMap' = FALSE
        /\ newViews' = FALSE
        /\ UNCHANGED pressed
        \* newViews returns before the activateOnMap arm. A drag
        \* (pressed) calls startBorderResizeFrom, which calls focusView.
        \* No drag calls focusView directly. The keyboard result matches.
        /\ IF wasNew
           THEN /\ newViewMapped' = TRUE
                /\ FocusResult("newWindow", TRUE)
           ELSE IF wasStore
           THEN /\ newViewMapped' = newViewMapped
                /\ FocusResult("activation", storedOK)
           ELSE /\ newViewMapped' = newViewMapped
                /\ lastOutcome' = "mapped"
                /\ keyboard' = keyboard
                /\ prevFocus' = prevFocus
                /\ attention' = attention
                /\ grant' = grant
                /\ grantOK' = grantOK
                /\ gotKeyboard' = gotKeyboard
                /\ deferred' = deferred
        /\ UNCHANGED <<
             exclusive,
             compositorMade, compositor,
             clientMade, client, clientSeat, clientSurface, clientHadFocus,
             storedOK, everStored,
             lastToken, lastAllowed,
             denialMissedAttention, focusedFromDenial
           >>

\* onExited. The compositor token stays.
ProgramExits ==
  /\ newViews
  /\ newViews' = FALSE
  /\ UNCHANGED <<
       keyboard, exclusive, prevFocus,
       mapped, activateOnMap, attention,
       pressed,
       compositorMade, compositor,
       clientMade, client, clientSeat, clientSurface, clientHadFocus,
       grant, grantOK, storedOK, everStored,
       gotKeyboard, deferred, newViewMapped,
       lastToken, lastAllowed, lastOutcome,
       denialMissedAttention, focusedFromDenial
     >>

PointerDown ==
  /\ ~pressed
  /\ pressed' = TRUE
  /\ UNCHANGED <<
       keyboard, exclusive, prevFocus,
       mapped, activateOnMap, attention,
       newViews,
       compositorMade, compositor,
       clientMade, client, clientSeat, clientSurface, clientHadFocus,
       grant, grantOK, storedOK, everStored,
       gotKeyboard, deferred, newViewMapped,
       lastToken, lastAllowed, lastOutcome,
       denialMissedAttention, focusedFromDenial
     >>

PointerUp ==
  /\ pressed
  /\ pressed' = FALSE
  /\ UNCHANGED <<
       keyboard, exclusive, prevFocus,
       mapped, activateOnMap, attention,
       newViews,
       compositorMade, compositor,
       clientMade, client, clientSeat, clientSurface, clientHadFocus,
       grant, grantOK, storedOK, everStored,
       gotKeyboard, deferred, newViewMapped,
       lastToken, lastAllowed, lastOutcome,
       denialMissedAttention, focusedFromDenial
     >>

\* CursorButtonPressed on this window calls focusView. So does
\* inputModeOverview.exit for the window that was clicked, after
\* unhideView if it was hidden. It runs the same focusView.
PointerFocusesView ==
  /\ mapped
  /\ ~exclusive
  /\ keyboard # "view"
  /\ keyboard' = "view"
  /\ gotKeyboard' = TRUE
  /\ attention' = FALSE
  /\ grant' = "user"
  /\ lastOutcome' = "clicked"
  /\ UNCHANGED <<
       exclusive, prevFocus,
       mapped, activateOnMap,
       newViews, pressed,
       compositorMade, compositor,
       clientMade, client, clientSeat, clientSurface, clientHadFocus,
       grantOK, storedOK, everStored,
       deferred, newViewMapped,
       lastToken, lastAllowed,
       denialMissedAttention, focusedFromDenial
     >>

\* The keyboard moves to the other surface, or to nothing.
PointerFocusesAway ==
  /\ ~exclusive
  /\ \E k \in {"none", "other"}:
       /\ k # keyboard
       /\ keyboard' = k
       /\ grant' = "none"
       /\ lastOutcome' = "left"
       /\ UNCHANGED <<
            exclusive, prevFocus,
            mapped, activateOnMap, attention,
            newViews, pressed,
            compositorMade, compositor,
            clientMade, client, clientSeat, clientSurface, clientHadFocus,
            grantOK, storedOK, everStored,
            gotKeyboard, deferred, newViewMapped,
            lastToken, lastAllowed,
            denialMissedAttention, focusedFromDenial
          >>

\* focusLayer. exclusiveLayer() becomes set. Not a layer list.
\* The layer surface is "layer", not the other client surface, so a
\* token for that other surface does not count as having the keyboard.
ExclusiveLayerOn ==
  /\ ~exclusive
  /\ exclusive' = TRUE
  /\ keyboard' = "layer"
  /\ grant' = "none"
  /\ IF keyboard = "view"
     THEN prevFocus' = TRUE
     ELSE UNCHANGED prevFocus
  /\ UNCHANGED <<
       mapped, activateOnMap, attention,
       newViews, pressed,
       compositorMade, compositor,
       clientMade, client, clientSeat, clientSurface, clientHadFocus,
       grantOK, storedOK, everStored,
       gotKeyboard, deferred, newViewMapped,
       lastToken, lastAllowed, lastOutcome,
       denialMissedAttention, focusedFromDenial
     >>

\* restoreFocus. The exclusive layer is gone. This window gets the
\* keyboard back when focusView had remembered it. Otherwise the
\* keyboard is cleared.
ExclusiveLayerOff ==
  /\ exclusive
  /\ exclusive' = FALSE
  /\ IF prevFocus
     THEN /\ keyboard' = "view"
          /\ prevFocus' = FALSE
          /\ gotKeyboard' = TRUE
          /\ attention' = FALSE
          /\ grant' = "restore"
          /\ lastOutcome' = "restored"
     ELSE /\ keyboard' = "none"
          /\ grant' = "none"
          /\ lastOutcome' = "layerGone"
          /\ UNCHANGED <<prevFocus, gotKeyboard, attention>>
  /\ UNCHANGED <<
       mapped, activateOnMap,
       newViews, pressed,
       compositorMade, compositor,
       clientMade, client, clientSeat, clientSurface, clientHadFocus,
       grantOK, storedOK, everStored,
       deferred, newViewMapped,
       lastToken, lastAllowed,
       denialMissedAttention, focusedFromDenial
     >>

Next ==
  \/ ExecProgram
  \/ ClientNewToken
  \/ RequestActivate
  \/ MapView
  \/ ProgramExits
  \/ PointerDown
  \/ PointerUp
  \/ PointerFocusesView
  \/ PointerFocusesAway
  \/ ExclusiveLayerOn
  \/ ExclusiveLayerOff

Spec == Init /\ [][Next]_vars

\* The promise in the comments of activation.go.
\* A client takes the keyboard only with a trusted token, or with a
\* token that has a seat and whose surface had the keyboard when the
\* token was made or has it now. A request before map is stored once
\* and applied on map. A denied request does not focus. While the
\* window is unmapped, attention is clear whenever an allow is stored
\* for map. A token newActivationToken creates is still trusted when
\* activationAllowed runs.
ActivationPromise ==
  /\ ((grant # "activation") \/ grantOK)
  /\ (activateOnMap => storedOK)
  /\ ((everStored /\ (~mapped)) => activateOnMap)
  /\ ((everStored /\ mapped) => (gotKeyboard \/ deferred))
  /\ (newViewMapped => (gotKeyboard \/ deferred))
  /\ ((lastToken # "compositor") \/ lastAllowed)
  /\ (activateOnMap => ~attention)
  /\ ~focusedFromDenial

====
