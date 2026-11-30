const ids = ["a", "b"];

const count = (v) => v.live.length;

const onLive = (v, id) => v.live.includes(id);

const leaked = (v) => ids.some((id) => !onLive(v, id) && v.panel[id]);

const barOk = (v) => (count(v) === 0 ? v.bar === "nil" : onLive(v, v.bar));

const panelUp = (v) => ids.some((id) => onLive(v, id) && v.panel[id]);

export const title = "Output and status bar";

export const state = (v) => {
  if (leaked(v)) return "Panel left on a destroyed output";
  if (!barOk(v)) return "Bar on a destroyed output";
  const n = count(v);
  const up = panelUp(v);
  if (n === 0) return "No output";
  if (n === 1) return up ? "Bar on the only output, panel up" : "Bar on the only output";
  return up ? "Bar on one of two outputs, panel up" : "Bar on one of two outputs";
};

export const step = (action, from, to) => {
  if (action === "NewOutput") {
    if (count(from) === 0 && to.bar !== "nil" && onLive(to, to.bar))
      return "the first output arrives and takes the bar";
    if (count(from) === 0) return "an output arrives and the bar stays clear";
    return "another output arrives";
  }
  if (action === "DestroyOutput") {
    if (leaked(to)) return "an output is destroyed and a panel stays on it";
    if (to.bar !== "nil" && !onLive(to, to.bar))
      return "an output is destroyed and the bar stays on it";
    if (count(to) === 0) return "the last output is destroyed and the bar clears";
    if (count(from) === 2 && count(to) === 1)
      return "an output is destroyed and the bar is on the one that remains";
    return "an output is destroyed";
  }
  if (action === "NewLayerSurface") return "a panel opens on an output";
  return null;
};

export const group = (v) => {
  if (leaked(v) || !barOk(v)) return "Broken";
  return count(v) === 0 ? "Down" : "Up";
};

export const colors = { Up: "teal", Down: "tan", Broken: "orange" };
