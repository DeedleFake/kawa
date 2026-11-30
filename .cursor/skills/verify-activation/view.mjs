export const title = "Activation and the keyboard";

export const state = (v) => {
  if (v.denialMissedAttention) return "Denied request left no attention";
  if (v.focusedFromDenial) return "Denied request took the keyboard";
  if (v.grant === "activation" && v.grantOK === false)
    return "Keyboard taken without a user gesture";
  if (v.lastToken === "compositor" && v.lastAllowed === false)
    return "Kawa's token was refused";
  if (v.activateOnMap && v.storedOK === false)
    return "A bad token was stored until map";
  if (
    ((v.everStored && v.mapped) || v.newViewMapped) &&
    !v.gotKeyboard &&
    !v.deferred
  )
    return "The window mapped and did not get the keyboard";
  if (v.everStored && !v.mapped && !v.activateOnMap)
    return "The stored activation was dropped";
  if (v.keyboard === "view") return "Window has the keyboard";
  if (v.exclusive && v.prevFocus) return "A layer holds the keyboard";
  if (v.activateOnMap) return "Activation is stored until map";
  if (v.attention) return "Window wants attention";
  if (!v.mapped && v.compositor && v.client) return "Both tokens exist";
  if (!v.mapped && v.compositor) return "Kawa started a program";
  if (!v.mapped && (v.client || v.clientMade)) return "A client token exists";
  if (v.mapped) return "Window is mapped";
  return "Window is not mapped";
};

export const step = (action, from) => {
  const labels = {
    ExecProgram: "kawa starts a program and makes a trusted token",
    ClientNewToken: "a client commits a token",
    RequestActivate: "the client asks to be activated",
    ProgramExits: "the started program exits",
    PointerDown: "a pointer button goes down",
    PointerUp: "a pointer button goes up",
    PointerFocusesView: "a click gives this window the keyboard",
    PointerFocusesAway: "the keyboard leaves this window",
    ExclusiveLayerOn: "a layer takes the keyboard for itself",
    ExclusiveLayerOff: "the layer lets the keyboard go",
  };
  if (action === "MapView") {
    if (from.newViews && from.pressed)
      return "the new window maps during a drag and is focused";
    if (from.newViews) return "the new window maps and takes the keyboard";
    if (from.activateOnMap)
      return "the window maps and the stored activation is applied";
    return "the window maps";
  }
  if (action === "RequestActivate" && from.keyboard === "view")
    return "the window already has the keyboard, so the request is ignored";
  return labels[action] ?? null;
};

export const group = (v) => {
  if (v.denialMissedAttention || v.focusedFromDenial) return "Broken";
  if (v.grant === "activation" && v.grantOK === false) return "Broken";
  if (v.lastToken === "compositor" && v.lastAllowed === false) return "Broken";
  if (v.keyboard === "view") return "Focused";
  if (v.attention) return "Attention";
  return "Waiting";
};

export const colors = {
  Focused: "teal",
  Attention: "tan",
  Waiting: "blue",
  Broken: "pink",
};
