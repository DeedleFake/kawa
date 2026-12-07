export const title = "Input modes, button and key delivery, and the overview dim";

const modeName = {
  normal: "Normal",
  move: "Moving a window",
  border: "Resizing from the border",
  menu: "Menu open",
  select: "Choosing a window",
  resize: "Drawing a resize box",
  new: "Drawing a new window",
  overview: "Overview open",
};

function held(pressed) {
  const names = [];
  if (pressed.left) names.push("left");
  if (pressed.right) names.push("right");
  if (names.length === 0) return "no button held";
  if (names.length === 1) return `${names[0]} held`;
  return "left and right held";
}

function unmatched(delivered) {
  if (delivered.left < 0) return "left";
  if (delivered.right < 0) return "right";
  return null;
}

function unmatchedKey(keyDelivered) {
  if (keyDelivered.super < 0) return "Super";
  if (keyDelivered.escape < 0) return "Escape";
  return null;
}

const dimOn = (v) => v.dim === "in" || v.dim === "on";

export const state = (v) => {
  const bad = unmatched(v.delivered);
  if (bad) return `Unmatched ${bad} release`;
  const badKey = unmatchedKey(v.keyDelivered);
  if (badKey) return `Unmatched ${badKey} key release`;
  if (!v.alive) return "Session ended";
  if (dimOn(v) && v.mode !== "overview") return `${modeName[v.mode]} with the overview dim still on`;
  if (v.mode === "overview" && !dimOn(v)) return "Overview open without its dim";
  return `${modeName[v.mode]}, ${held(v.pressed)}`;
};

function button(from, to) {
  if (from.pressed.left !== to.pressed.left) return "left";
  if (from.pressed.right !== to.pressed.right) return "right";
  return "button";
}

function menuChoice(to) {
  if (!to.alive) return "the session logs out";
  if (to.mode === "new") return "the new-window box starts";
  if (to.mode === "overview") return "the overview opens";
  if (to.mode === "select") {
    const item = {
      resize: "Resize",
      tile: "Tile",
      move: "Move",
      close: "Close",
      hide: "Hide",
    };
    return `${item[to.selectThen]} waits for a window`;
  }
  return "the menu closes";
}

export const step = (action, from, to) => {
  const b = button(from, to);
  const labels = {
    NormalPressStatusBar: `the ${b} button goes down on the status bar and a menu opens`,
    NormalPressLayer: `the ${b} button goes down on a layer and the press is delivered`,
    NormalPressEmpty:
      to.mode === "menu"
        ? `the ${b} button goes down on empty space and the main menu opens`
        : `the ${b} button goes down on empty space`,
    NormalPressSurface: `the ${b} button goes down on a window and the press is delivered`,
    NormalPressBorder:
      to.mode === "border"
        ? `the ${b} button goes down on a window border and a border resize starts`
        : to.mode === "move"
          ? `the ${b} button goes down on a window border and a move starts`
          : `the ${b} button goes down on a tiled window border`,
    NormalRelease: `the ${b} button comes up and the release is delivered`,
    MovePress: `the ${b} button goes down during a move`,
    MoveRelease: `the ${b} button comes up and the move delivers the release`,
    BorderPress: `the ${b} button goes down during a border resize`,
    BorderRelease: `the ${b} button comes up and the border resize delivers the release`,
    MenuPress: `the ${b} button goes down while a menu is open`,
    MenuRelease:
      to.mode === "menu"
        ? `the ${b} button comes up and the menu stays open`
        : `the ${b} button comes up and ${menuChoice(to)}`,
    SelectPress:
      to.mode === "normal"
        ? `the ${b} button goes down and choosing a window is cancelled`
        : to.mode === "move"
          ? `the ${b} button goes down on a window and a move starts`
          : to.mode === "resize"
            ? `the ${b} button goes down on a window and resize mode starts`
            : to.view !== from.view
              ? `the ${b} button goes down on a window and the window changes`
              : `the ${b} button goes down on a window and the window is asked to close`,
    SelectRelease: `the ${b} button comes up while choosing a window`,
    ResizePress:
      to.resizing
        ? `the ${b} button goes down and the resize box starts`
        : `the ${b} button goes down and the resize box is cancelled`,
    ResizeRelease:
      to.mode !== "normal"
        ? `the ${b} button comes up before the resize box has started`
        : to.delivered[b] < from.delivered[b]
          ? `the ${b} button comes up, the resize box ends, and the release is delivered`
          : `the ${b} button comes up and the resize box ends`,
    NewPress:
      to.dragging
        ? `the ${b} button goes down and the new-window drag starts`
        : `the ${b} button goes down and the new-window box is cancelled`,
    NewRelease: to.mode === "normal"
      ? `the ${b} button comes up and the new-window box ends`
      : `the ${b} button comes up before the new-window drag has started`,
    ResizeDrag: "the resize box grows large enough and a border resize starts",
    NewDrag: "the new-window box grows large enough",
    XdgRequestMove: "the window asks to be moved while a button is held",
    XdgRequestResize: "the window asks to be resized while a button is held",
    XwaylandRequestMove: "the X11 window sends a move request",
    XwaylandRequestResize: "the X11 window sends a resize request",
    MapNewView:
      to.mode === "border" && from.mode !== "border"
        ? "the New box's window maps while a button is held and a border resize starts"
        : "the New box's window maps",
    MapView: "a window maps",
    ProgramExits: "the program the New box started exits",
    CursorAxis: "the wheel scrolls",
    KeyPress: (() => {
      const k = from.keyDown.super !== to.keyDown.super ? "Super" : "Escape";
      if (from.mode === "overview" && to.mode !== "overview") return `${k} goes down and the overview closes`;
      if (from.mode === "overview") return `${k} goes down and the overview takes it`;
      return `${k} goes down and the window gets it`;
    })(),
    KeyRelease: (() => {
      const k = from.keyDown.super !== to.keyDown.super ? "Super" : "Escape";
      if (from.mode !== "overview" && to.mode === "overview") return `${k} comes up, a Super tap, and the overview opens`;
      if (from.mode === "overview" && to.mode !== "overview") return `${k} comes up, a Super tap, and the overview closes`;
      return `${k} comes up and the window gets it`;
    })(),
    ScrimTweenDone: to.dim === "on" ? "the dim finishes fading in" : "the dim finishes fading out",
    DestroyView:
      from.mode === "move" || from.mode === "border" || from.mode === "resize"
        ? "the targeted window is destroyed and the mode returns to normal"
        : "the window is destroyed",
    OverviewPress: `the ${b} button goes down during the overview`,
    OverviewRelease:
      to.view !== from.view
        ? `the ${b} button comes up on a hidden window, which is shown and focused, and the overview closes`
        : `the ${b} button comes up and the overview closes`,
    Done: null,
  };
  return labels[action] ?? null;
};

export const group = (v) => {
  if (unmatched(v.delivered) || unmatchedKey(v.keyDelivered)) return "Broken";
  if (dimOn(v) !== (v.mode === "overview")) return "Broken";
  if (!v.alive) return "Ended";
  return "Running";
};

export const colors = { Running: "teal", Broken: "tan", Ended: "purple" };
