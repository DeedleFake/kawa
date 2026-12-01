const boxOf = (v) => v.box["1"];
const appliedOf = (v) => v.applied["1"];
const exited = (v) => v.exitDone["1"];
const queued = (v) => v.queue["1"] !== undefined;

const kind = (v) => {
  if (v.execCount > 1) return ["A second exec stored another box", "Holding"];
  if (v.appliedAfterExit["1"]) return ["The box was applied after exit", "Settled"];
  if (appliedOf(v) > 1) return ["A second map applied the box", "Settled"];

  const box = boxOf(v);
  const took = appliedOf(v) > 0;
  const waiting = queued(v);

  if (exited(v) && box !== "absent") return ["Exit was read and the box is still held", "Holding"];
  if (took && exited(v)) return ["Map took the box and the program has exited", "Settled"];
  if (took && waiting) return ["Map took the box, exit still in the pipe", "Settled"];
  if (took) return ["Map took the box", "Settled"];

  if (exited(v) && v.mapsDone > 0) return ["Exit dropped the box and the window was placed normally", "Settled"];
  if (exited(v)) return ["Exit dropped the box", "Settled"];
  if (waiting && box === "shared") return ["The program has exited and the box still follows the drag", "Holding"];
  if (waiting && box === "frozen") return ["The program has exited and the drag has ended", "Holding"];
  if (box === "shared") return ["The box follows the drag", "Holding"];
  if (box === "frozen") return ["The drag has ended and the box is still held", "Holding"];
  if (v.mode === "replaced") return ["The drag ended before a program started", "Choosing"];
  if (v.dragging) return ["Dragging", "Choosing"];
  return ["Waiting for the drag", "Choosing"];
};

export const title = "New window box";

export const state = (v) => kind(v)[0];

export const group = (v) => kind(v)[1];

export const step = (action, from, to) => {
  if (action === "PressRight") return "the right button starts the drag";
  if (action === "Nudge") return "the drag is still too small to start a program";
  if (action === "MoveLarge") {
    if (from.execCount < to.execCount) return "exec stores the drag rect for this program";
    return "the pointer moves and the shared box follows";
  }
  if (action === "Release") return "the button goes up and the drag mode ends";
  if (action === "ProcessExits") return "the wait goroutine writes the pid to the pipe";
  if (action === "OnExited") {
    if (boxOf(from) === "absent") return "the event loop reads the pid";
    return "the event loop reads the pid and drops the box";
  }
  if (action === "ResizeRead") return "the new view reads the box and leaves it in place";
  if (action === "Map") {
    if (appliedOf(from) < appliedOf(to)) {
      if (from.buttonDown) return "map consumes the box and the drag becomes a resize";
      return "map consumes the box";
    }
    return "map finds no box and places the window like any other";
  }
  return null;
};

export const colors = { Choosing: "teal", Holding: "orange", Settled: "tan" };
