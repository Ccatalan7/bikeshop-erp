// Recibe los avisos de pedidos de AliExpress (20261228220000): una compra nueva
// entra sola al ERP. AliExpress da medio segundo para contestar y, si no, repite a
// la media hora: se comprueba la firma, se contesta y el número se anota después.

import { aliExpressApp } from "../_shared/aliexpress_client.ts";
import {
  type AliExpressNotice,
  isFromAliExpress,
  readNotice,
} from "../_shared/aliexpress_notice.ts";

declare const EdgeRuntime: { waitUntil(work: Promise<unknown>): void } | undefined;

async function note(notice: AliExpressNotice): Promise<void> {
  const key = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY") ?? "";
  const response = await fetch(
    `${Deno.env.get("SUPABASE_URL") ?? ""}/rest/v1/rpc/note_aliexpress_notice`,
    {
      method: "POST",
      headers: {
        apikey: key,
        Authorization: `Bearer ${key}`,
        "Content-Type": "application/json",
      },
      body: JSON.stringify({
        p_buyer: notice.buyer,
        p_order_id: notice.orderId,
        p_status: notice.status,
      }),
      signal: AbortSignal.timeout(20_000),
    },
  );
  const known = await response.text();
  // Qué pasó y si era de una cuenta conectada. Nunca el número.
  console.log("[ALIEXPRESS-NOTICE]", notice.status, response.status, known.slice(0, 20));
}

Deno.serve(async (req) => {
  if (req.method !== "POST") return new Response(null, { status: 405 });
  const app = aliExpressApp();
  const body = await req.text();
  if (!app || body.length > 16_384) return new Response(null, { status: app ? 413 : 503 });
  if (!(await isFromAliExpress(body, req.headers.get("authorization"), app))) {
    console.warn("[ALIEXPRESS-NOTICE] sin firma");
    return new Response(null, { status: 401 });
  }
  const notice = readNotice(body);
  if (notice) {
    const work = note(notice).catch((error) =>
      console.error("[ALIEXPRESS-NOTICE]", error instanceof Error ? error.name : "unexpected")
    );
    if (typeof EdgeRuntime === "undefined") await work;
    else EdgeRuntime.waitUntil(work);
  } else {
    console.log("[ALIEXPRESS-NOTICE] otro aviso");
  }
  return new Response("ok", { status: 200 });
});
