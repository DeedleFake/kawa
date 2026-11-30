export const title = "XDG size handshake";

const caughtUp = (v) => v.sizeSerial === 0 || v.clientSerial >= v.sizeSerial;

const broken = (v) => {
  if (v.unacked > 1) return "A second size went out before the ack";
  if (!v.initialized && v.shown !== 0) return "A size was sent before the surface was ready";
  if (v.initialized && v.shown === 0) return "The first configure was not sent";
  if (v.initialized && v.hasPending && caughtUp(v)) return "The stored size was never sent";
  if (v.initialized && !v.hasPending && v.wanted !== v.shown) return "The sent size is not the requested size";
  if (v.initialized && v.hasPending && v.wanted !== v.pendingSize) return "The stored size is not the requested size";
  return null;
};

export const state = (v) => {
  const bad = broken(v);
  if (bad) return bad;
  if (!v.initialized && v.sizeSerial === 0 && !v.hasPending) return "Surface not initialized";
  if (!v.initialized) return "Unmapped with a stale serial";
  if (v.hasPending) return "Newer size stored";
  if (!caughtUp(v)) return "Waiting for the client to ack";
  return "Client has acked the size";
};

export const step = (action, from, to) => {
  if (action === "Resize" && to && !to.initialized) {
    return "a resize is dropped before the surface is ready";
  }
  if (action === "Resize" && to && to.hasPending) {
    return "a newer size is stored";
  }
  if (action === "Resize") return "a size configure is sent";
  if (action === "InitialCommit") {
    return "the initial commit clears the old serial and sends a size";
  }
  if (action === "LaterCommit" && from && from.hasPending) {
    return "the client acks and the stored size is sent";
  }
  if (action === "LaterCommit") return "the client acks the size";
  if (action === "UnmapCommit") return "the client unmaps and the surface starts over";
  return null;
};

export const group = (v) => {
  if (broken(v)) return "Broken";
  if (!v.initialized) return "Not ready";
  if (v.hasPending || v.clientSerial < v.sizeSerial) return "Waiting";
  return "Acked";
};

export const colors = {
  "Not ready": "tan",
  Waiting: "orange",
  Acked: "teal",
  Broken: "pink",
};
