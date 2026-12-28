// El aviso que manda AliExpress cuando un pedido de la cuenta conectada cambia
// (DROPSHIPPER_ORDER_STATUS_UPDATE, docs 1478 y 1679): se creó, se pagó, se
// despachó, se confirmó o se cerró.
//
// Viene firmado con la clave de la aplicación: HMAC-SHA256 del número de la
// aplicación seguido del cuerpo tal como llegó, en hexadecimal. Sin esa firma no
// se hace nada. Del aviso sólo se usa el número: lo demás se lee después por la
// vía oficial.

import type { AliExpressApp } from "./aliexpress_client.ts";

export type AliExpressNotice = { buyer: string; orderId: string; status: string };

/** Compara sin que la demora diga cuánto calzó. */
function same(a: string, b: string): boolean {
  let gap = a.length ^ b.length;
  for (let i = 0; i < a.length; i += 1) gap |= a.charCodeAt(i) ^ (b.charCodeAt(i) || 0);
  return gap === 0;
}

export async function signNotice(body: string, app: AliExpressApp): Promise<string> {
  const encoder = new TextEncoder();
  const key = await crypto.subtle.importKey(
    "raw",
    encoder.encode(app.secret),
    { name: "HMAC", hash: "SHA-256" },
    false,
    ["sign"],
  );
  const digest = await crypto.subtle.sign("HMAC", key, encoder.encode(app.key + body));
  return [...new Uint8Array(digest)].map((byte) => byte.toString(16).padStart(2, "0")).join("");
}

export async function isFromAliExpress(
  body: string,
  signature: string | null,
  app: AliExpressApp,
): Promise<boolean> {
  return same(await signNotice(body, app), (signature ?? "").trim().toLowerCase());
}

/** Nulo si no habla de un pedido: su aviso de prueba, por ejemplo. */
export function readNotice(body: string): AliExpressNotice | null {
  let said: Record<string, unknown>;
  try {
    // Un número de pedido de más de 16 cifras no cabe en un número de JavaScript.
    said = JSON.parse(body.replace(/:\s*(\d{16,})(?=\s*[,}])/g, ':"$1"')) ?? {};
  } catch (_) {
    return null;
  }
  const data = (said.data ?? {}) as Record<string, unknown>;
  const text = (value: unknown) =>
    typeof value === "string" || typeof value === "number" ? String(value).trim() : "";
  const buyer = text(data.buyerId) || text(said.seller_id);
  const orderId = text(data.orderId) || text(data.trade_order_id);
  if (!/^\d{4,20}$/.test(buyer) || !/^\d{15,20}$/.test(orderId)) return null;
  return {
    buyer,
    orderId,
    status: (text(data.orderStatus) || text(data.order_status)).slice(0, 60),
  };
}
