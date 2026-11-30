export const title = "Where the window lives";

// Labels are what a person sees. Mapped and unmapped share a label when
// focus and the lists already say which promise is at stake. A plain map
// then stays inside one label, and the chart omits it.

export const state = (v) => {
  if (v.crashed) return "Delete on a missing index";
  const lists =
    (v.views > 0 ? 1 : 0) + (v.tiled > 0 ? 1 : 0) + (v.hidden > 0 ? 1 : 0);
  const copies = v.views + v.tiled + v.hidden;
  if (lists > 1 || copies > 1) return "In two places";
  if (v.hidden > 0 && v.focused) return "Hidden, keyboard still here";
  if (v.hidden > 0) return "Hidden";
  if (v.tiled > 0) return "Tiled";
  if (v.views > 0 && v.focused) return "Floating with the keyboard";
  if (v.views > 0) return "Floating";
  if (v.destroyed) return "Destroyed";
  return "Not listed";
};

export const step = (action, from, to) => {
  if (action === "HideView") {
    if (from.hidden > 0) return "the client asks to minimize again";
    if (from.tiled > 0) return "the client asks to minimize a tiled window";
    return "the client asks to minimize";
  }
  if (action === "ToggleViewTiling") {
    if (to.crashed) return "the client asks to maximize [while it is mapped]";
    if (from.tiled > 0) return "the client asks to maximize, and it floats again";
    if (to.tiled > from.tiled) return "the client asks to maximize, and it tiles";
    // tileView returns before the index when the view is not mapped.
    return null;
  }
  if (action === "OnMapView") return "the surface maps";
  if (action === "OnMapViewAndFocus") return "the surface maps and takes the keyboard";
  if (action === "FocusView") return "the window takes the keyboard";
  if (action === "UnhideView") return "the window is shown again";
  if (action === "OnDestroyView") {
    const lists =
      (from.views > 0 ? 1 : 0) +
      (from.tiled > 0 ? 1 : 0) +
      (from.hidden > 0 ? 1 : 0);
    const copies = from.views + from.tiled + from.hidden;
    // Destroy after the promise has already broken is not part of the
    // shortest failure. Those arrows are omitted.
    if (from.crashed || lists > 1 || copies > 1 || (from.hidden > 0 && from.focused))
      return null;
    return "the window is destroyed";
  }
  return null;
};

export const group = (v) => {
  const lists =
    (v.views > 0 ? 1 : 0) + (v.tiled > 0 ? 1 : 0) + (v.hidden > 0 ? 1 : 0);
  const copies = v.views + v.tiled + v.hidden;
  if (v.crashed || lists > 1 || copies > 1 || (v.hidden > 0 && v.focused))
    return "Broken";
  return "Sound";
};

export const colors = { Sound: "teal", Broken: "tan" };
