export const title = "Cancel and teardown";

export const state = (v) => {
  if (v.pipe === "closed") return "Pipe closed";
  if (v.callback === "running") return "Cancel write in progress";
  if (v.loop === "exited") return "Event loop stopped";
  if (v.loop === "running") return "Event loop running";
  return "Run started";
};

export const step = (action) => {
  const labels = {
    ContextCancels: "the Run context is canceled",
    CallbackStarts: "the cancel callback starts",
    CallbackWrites: "the callback writes the cancel byte",
    EventLoopStarts: "the event loop starts",
    CancelEndsLoop: "the event loop reads the byte and stops",
    UserLogsOut: "the user logs out",
    WaitForCallback: "Run waits for the callback or stops it",
    ClosePipe: "teardown closes the cancel pipe",
    Done: "teardown is finished",
  };
  return labels[action] ?? null;
};

export const group = (v) => (v.pipe === "closed" ? "Down" : "Up");

export const colors = { Up: "teal", Down: "tan" };
