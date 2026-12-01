export const title = "Layer shell keyboard";

const eligible = (v) =>
  v.phase === "live" &&
  v.mapped === true &&
  v.ki !== "none" &&
  (v.ki !== "exclusive" || v.layer === "overlay" || v.layer === "top");

export const state = (v) => {
  if (v.focus === "layer" && eligible(v)) return "Panel has the keyboard";
  if (v.focus === "layer") return "Panel keeps the keyboard";
  if (v.focus === "nothing") return "Nobody has the keyboard";
  return "Window has the keyboard";
};

export const step = (action, from, to) => {
  if (action === "New") return "a panel is created";
  if (action === "Map") {
    if (from.focus !== "layer" && to.focus === "layer")
      return "the panel is mapped and takes the keyboard";
    return "the panel is mapped";
  }
  if (action === "Unmap") {
    if (from.focus === "layer" && to.focus === "view")
      return "the panel is unmapped and the window gets the keyboard back";
    if (from.focus === "layer" && to.focus === "layer")
      return "the panel is unmapped and keeps the keyboard";
    return "the panel is unmapped";
  }
  if (action === "Commit") {
    const moved = from.layer !== to.layer;
    const kiChanged = from.ki !== to.ki;
    if (from.focus !== "layer" && to.focus === "layer")
      return "the panel asks for the keyboard";
    if (from.focus === "layer" && to.focus === "view")
      return "the panel gives the keyboard back";
    if (moved && to.focus === "layer" && (to.layer === "background" || to.layer === "bottom"))
      return "the panel moves below the windows and keeps the keyboard";
    if (moved && to.ki === "exclusive" && to.focus !== "layer")
      return "the panel moves onto a top layer and asks for an exclusive keyboard";
    if (moved) return "the panel changes layer";
    if (kiChanged) return "the panel changes keyboard interactivity";
    return "the panel commits";
  }
  if (action === "Destroy") {
    if (to.focus === "layer") return "the panel is destroyed and keeps the keyboard";
    return "the panel is destroyed";
  }
  if (action === "Done") return "the panel is gone";
  return null;
};

export const group = (v) => {
  if (v.focus === "layer" && eligible(v)) return "Held";
  if (v.focus === "layer") return "Stuck";
  return "Window";
};

export const colors = { Held: "teal", Stuck: "pink", Window: "tan" };
