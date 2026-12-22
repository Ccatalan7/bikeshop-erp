const UUID_PATTERN = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;
const TOKEN_PATTERN = /^[0-9a-f]{64}$/;

export type WatchTicket =
  | { kind: "catalog"; token: string }
  | { kind: "answer"; answerId: string; token: string };

/// El boleto que manda la base: la lista de modelos, o una respuesta de la prueba.
export function parseWatchTicket(raw: string): WatchTicket | null {
  let payload: unknown;
  try {
    payload = JSON.parse(raw);
  } catch (_) {
    return null;
  }
  if (!payload || typeof payload !== "object" || Array.isArray(payload)) return null;
  const { catalog, answer_id: answerId, token } = payload as Record<string, unknown>;
  if (typeof token !== "string" || !TOKEN_PATTERN.test(token)) return null;
  if (catalog !== undefined) {
    return catalog === true && answerId === undefined ? { kind: "catalog", token } : null;
  }
  return typeof answerId === "string" && UUID_PATTERN.test(answerId)
    ? { kind: "answer", answerId, token }
    : null;
}
