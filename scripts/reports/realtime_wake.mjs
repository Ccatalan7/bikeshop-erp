// Escucha el tema público `agent-wake:problem-reports` de Supabase Realtime
// sin dependencias: WebSocket global de Node y el protocolo Phoenix de
// Realtime (unirse, latido cada 25 s, mensajes «broadcast»).
//
// El tema no lleva contenido (20261205003000): sólo «hay un reporte
// esperando». Quien escucha lee el reporte con la credencial de la base.

const TOPIC = "agent-wake:problem-reports";
const HEARTBEAT_MS = 25_000;

/**
 * Se queda conectado y llama `onWake()` con cada aviso, y `onConnected()`
 * cada vez que la conexión queda lista (la primera y tras cada caída: lo que
 * llegó mientras no había conexión se recupera leyendo la base).
 * Devuelve `stop()`.
 */
export function listenForWake({ url, apiKey, onWake, onConnected, log = () => {} }) {
  let socket = null;
  let heartbeat = null;
  let ref = 0;
  let stopped = false;
  let retryMs = 1_000;
  let retryTimer = null;

  const endpoint = new URL("/realtime/v1/websocket", url);
  endpoint.protocol = endpoint.protocol === "http:" ? "ws:" : "wss:";
  endpoint.searchParams.set("apikey", apiKey);
  endpoint.searchParams.set("vsn", "1.0.0");

  const send = (message) => {
    if (socket?.readyState === WebSocket.OPEN) socket.send(JSON.stringify(message));
  };

  const connect = () => {
    if (stopped) return;
    socket = new WebSocket(endpoint);
    const joinRef = String(++ref);
    socket.addEventListener("open", () => {
      send({
        topic: `realtime:${TOPIC}`,
        event: "phx_join",
        payload: {
          config: {
            broadcast: { self: false, ack: false },
            presence: { key: "" },
            postgres_changes: [],
            private: false,
          },
        },
        ref: joinRef,
        join_ref: joinRef,
      });
      heartbeat = setInterval(() => {
        send({ topic: "phoenix", event: "heartbeat", payload: {}, ref: String(++ref) });
      }, HEARTBEAT_MS);
    });
    socket.addEventListener("message", (event) => {
      let message;
      try {
        message = JSON.parse(String(event.data));
      } catch {
        return;
      }
      if (message.event === "phx_reply" && message.ref === joinRef) {
        if (message.payload?.status === "ok") {
          retryMs = 1_000;
          log("conectado al tema de reportes");
          onConnected?.();
        } else {
          log(`el tema rechazó la unión: ${JSON.stringify(message.payload).slice(0, 300)}`);
          socket.close();
        }
        return;
      }
      if (message.event === "broadcast" && message.topic === `realtime:${TOPIC}`) {
        onWake();
      }
      if (message.event === "phx_error" || message.event === "phx_close") {
        socket.close();
      }
    });
    const reconnect = (why) => {
      clearInterval(heartbeat);
      heartbeat = null;
      if (stopped || retryTimer) return;
      log(`conexión caída (${why}); reintento en ${Math.round(retryMs / 1000)} s`);
      retryTimer = setTimeout(() => {
        retryTimer = null;
        connect();
      }, retryMs);
      retryMs = Math.min(retryMs * 2, 60_000);
    };
    socket.addEventListener("close", (event) => reconnect(`cerrada ${event.code}`));
    socket.addEventListener("error", () => reconnect("error"));
  };

  connect();
  return () => {
    stopped = true;
    clearInterval(heartbeat);
    clearTimeout(retryTimer);
    socket?.close();
  };
}
