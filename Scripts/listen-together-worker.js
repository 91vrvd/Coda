// Ready-to-deploy Cloudflare Worker + Durable Object WebSocket relay for Coda「一起听」.
// Deploy via `wrangler deploy` with a Durable Object binding named `ROOMS` -> `MusicRoom`.

export default {
  async fetch(request, env) {
    const url = new URL(request.url);
    const match = url.pathname.match(/^\/room\/([A-Za-z0-9_-]{3,32})$/);
    if (!match) {
      return new Response("Coda Listen Together Relay OK", { status: 200 });
    }
    const id = env.ROOMS.idFromName(match[1]);
    return env.ROOMS.get(id).fetch(request);
  },
};

export class MusicRoom {
  constructor(state) {
    this.state = state;
    this.sessions = new Set();
    this.lastState = null;
  }

  async fetch(request) {
    if (request.headers.get("Upgrade") !== "websocket") {
      return new Response("Expected WebSocket", { status: 426 });
    }
    const pair = new WebSocketPair();
    const [client, server] = Object.values(pair);
    server.accept();
    this.sessions.add(server);

    if (this.lastState) {
      try {
        server.send(this.lastState);
      } catch {}
    }

    server.addEventListener("message", (event) => {
      const text = typeof event.data === "string" ? event.data : "";
      if (!text) return;
      try {
        const parsed = JSON.parse(text);
        if (parsed?.kind === "state") {
          this.lastState = text;
        }
      } catch {}
      for (const peer of this.sessions) {
        if (peer !== server) {
          try {
            peer.send(text);
          } catch {
            this.sessions.delete(peer);
          }
        }
      }
    });

    const cleanup = () => this.sessions.delete(server);
    server.addEventListener("close", cleanup);
    server.addEventListener("error", cleanup);

    return new Response(null, { status: 101, webSocket: client });
  }
}
