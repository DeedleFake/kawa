export const title = "How a window is drawn as it opens, hides, and closes";

export const state = (v) => {
  if (v.closing && !v.framed) return "Closing animation for a window the last frame did not show";
  if (v.closing && (v.list === "hidden" || v.mode === "overview")) return "Closing animation away from where the window is drawn";
  if (v.closing && v.closingRect !== "rest") return "Closing animation from a rect the window was not drawn at";
  if (v.destroyed) return v.closing ? "Closing animation" : "Gone";
  if (!v.mapped) return v.shownFrame !== "none" ? "Unmapped since the last frame" : "Not on screen";
  if (v.mode === "overview") return "In the overview";
  if (v.list === "hidden") return v.hiding ? "Shrinking away" : "Hidden";
  return "On screen";
};

export const step = (action, from, to) => {
  const labels = {
    OnMapView: "the window maps",
    FrameDrawn: "a frame is drawn",
    XdgClientUnmaps: "the XDG client unmaps the window",
    XwaylandWithdraws: "the X11 window is withdrawn and lives on",
    HideView: "the window is hidden",
    UnhideView: "the window is unhidden",
    ToggleViewTiling: "the window is tiled or floated",
    HideTweenDone: "the hide animation ends",
    StartOverview: "the overview opens",
    ExitOverview: "the overview closes",
    OverviewReplaced: "a move or resize replaces the overview",
    OnDestroyView: to.closing ? "the window is destroyed and its closing animation starts" : "the window is destroyed",
    Done: null,
  };
  return labels[action] ?? null;
};

export const group = (v) => {
  if (v.closing && (!v.framed || v.closingRect !== "rest" || v.list === "hidden" || v.mode === "overview")) return "Broken";
  if (v.destroyed) return "Ended";
  return "Running";
};

export const colors = { Running: "teal", Broken: "tan", Ended: "purple" };
