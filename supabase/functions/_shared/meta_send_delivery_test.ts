import { assert, assertEquals } from "https://deno.land/std@0.168.0/testing/asserts.ts";
import { deliverPreparedMetaSend, type MetaDeliveryRpc } from "./meta_send_delivery.ts";

// Lo que `meta-send` respondía antes de que la entrega se separara
// (2026-12-11): cada camino con su estado HTTP y su cuerpo.

const PREPARED = {
  replayed: false,
  attempt_id: "11111111-1111-4111-8111-111111111111",
  state: "prepared",
  channel_id: "22222222-2222-4222-8222-222222222222",
  provider: "instagram",
  external_account_id: "17841400000000000",
  external_user_id: "998877665544",
};

type Call = { fn: string; args: Record<string, unknown> };

function fakeRpc(overrides: Record<string, { data: unknown; error: unknown }> = {}) {
  const calls: Call[] = [];
  const rpc: MetaDeliveryRpc = (fn, args) => {
    calls.push({ fn, args });
    if (fn in overrides) {
      return Promise.resolve(overrides[fn] as { data: unknown; error: null });
    }
    if (fn === "get_meta_channel_access_token") {
      return Promise.resolve({ data: { access_token: "token-de-prueba" }, error: null });
    }
    if (fn === "finalize_meta_outbound_send") {
      return Promise.resolve({
        data: {
          attempt_id: PREPARED.attempt_id,
          state: "finalized",
          message_id: "33333333-3333-4333-8333-333333333333",
          client_message_id: "after-hours:x",
          external_message_id: "mid.abc",
          external_status: "sent",
        },
        error: null,
      });
    }
    return Promise.resolve({ data: { ok: true }, error: null });
  };
  return { calls, rpc };
}

function fetchReturning(status: number, body: unknown) {
  const requests: { url: string; init: RequestInit }[] = [];
  const fetchImpl = ((url: string, init: RequestInit) => {
    requests.push({ url, init });
    return Promise.resolve(new Response(JSON.stringify(body), { status }));
  }) as unknown as typeof fetch;
  return { requests, fetchImpl };
}

Deno.test("un texto que Meta acepta queda finalizado con su mensaje", async () => {
  const { calls, rpc } = fakeRpc();
  const { requests, fetchImpl } = fetchReturning(200, { message_id: "mid.abc", recipient_id: "9" });
  const result = await deliverPreparedMetaSend({
    rpc,
    prepared: PREPARED,
    message: "Hola, buenas noches.",
    graphVersion: "v25.0",
    fetchImpl,
  });
  assertEquals(result.status, 200);
  assertEquals(result.body.ok, true);
  assertEquals(result.body.message_id, "33333333-3333-4333-8333-333333333333");
  assertEquals(result.body.external_message_id, "mid.abc");
  // Instagram va a /me/messages con el token de la página.
  assertEquals(requests[0].url, "https://graph.facebook.com/v25.0/me/messages");
  assertEquals(
    (requests[0].init.headers as Record<string, string>).Authorization,
    "Bearer token-de-prueba",
  );
  assertEquals(JSON.parse(String(requests[0].init.body)), {
    recipient: { id: "998877665544" },
    message: { text: "Hola, buenas noches." },
  });
  assertEquals(calls.map((call) => call.fn), [
    "get_meta_channel_access_token",
    "accept_meta_outbound_attempt",
    "finalize_meta_outbound_send",
  ]);
});

Deno.test("un 4xx de Meta es un rechazo: se anota y se puede reintentar", async () => {
  const { calls, rpc } = fakeRpc();
  const { fetchImpl } = fetchReturning(400, {
    error: { message: "(#10) Fuera de la ventana", type: "OAuthException", code: 10 },
  });
  const result = await deliverPreparedMetaSend({
    rpc,
    prepared: PREPARED,
    message: "Hola",
    graphVersion: "v25.0",
    fetchImpl,
  });
  assertEquals(result.status, 409);
  assertEquals(result.body, {
    ok: false,
    accepted: false,
    provider_accepted: false,
    outcome_unknown: false,
    retry_safe: true,
    attempt_id: PREPARED.attempt_id,
    error: { code: "meta_10", message: "(#10) Fuera de la ventana" },
  });
  const mark = calls.find((call) => call.fn === "mark_meta_outbound_attempt")!;
  assertEquals(mark.args.p_state, "provider_rejected");
  assertEquals(mark.args.p_error_code, "meta_10");
});

Deno.test("un 5xx de Meta queda incierto y no se reintenta solo", async () => {
  const { calls, rpc } = fakeRpc();
  const { fetchImpl } = fetchReturning(503, {});
  const result = await deliverPreparedMetaSend({
    rpc,
    prepared: PREPARED,
    message: "Hola",
    graphVersion: "v25.0",
    fetchImpl,
  });
  assertEquals(result.status, 502);
  assertEquals(result.body.outcome_unknown, true);
  assertEquals(result.body.retry_safe, false);
  assertEquals(
    calls.find((call) => call.fn === "mark_meta_outbound_attempt")!.args.p_state,
    "outcome_unknown",
  );
});

Deno.test("sin red no se sabe si llegó", async () => {
  const { rpc } = fakeRpc();
  const fetchImpl = (() => Promise.reject(new TypeError("sin red"))) as unknown as typeof fetch;
  const result = await deliverPreparedMetaSend({
    rpc,
    prepared: PREPARED,
    message: "Hola",
    graphVersion: "v25.0",
    fetchImpl,
  });
  assertEquals(result.status, 502);
  assertEquals(result.body.error, {
    code: "provider_network_error",
    message: "El resultado del envío no es concluyente.",
  });
});

Deno.test("Meta sin id de mensaje queda incierto", async () => {
  const { rpc } = fakeRpc();
  const { fetchImpl } = fetchReturning(200, {});
  const result = await deliverPreparedMetaSend({
    rpc,
    prepared: PREPARED,
    message: "Hola",
    graphVersion: "v25.0",
    fetchImpl,
  });
  assertEquals(result.status, 502);
  assertEquals(result.body.error, { code: "provider_missing_message_id" });
});

Deno.test("sin credencial del canal no se llama a Meta", async () => {
  const { calls, rpc } = fakeRpc({
    get_meta_channel_access_token: { data: null, error: { code: "P0002" } },
  });
  const { requests, fetchImpl } = fetchReturning(200, { message_id: "x" });
  const result = await deliverPreparedMetaSend({
    rpc,
    prepared: PREPARED,
    message: "Hola",
    graphVersion: "v25.0",
    fetchImpl,
  });
  assertEquals(result.status, 503);
  assertEquals(result.body.error, { code: "credential_unavailable" });
  assertEquals(requests.length, 0);
  assertEquals(
    calls.find((call) => call.fn === "mark_meta_outbound_attempt")!.args.p_state,
    "preflight_failed",
  );
});

Deno.test("un recibo sin canal o sin intento se rechaza", async () => {
  const { rpc } = fakeRpc();
  const { fetchImpl } = fetchReturning(200, {});
  const noChannel = await deliverPreparedMetaSend({
    rpc,
    prepared: { ...PREPARED, channel_id: null },
    message: "Hola",
    graphVersion: "v25.0",
    fetchImpl,
  });
  assertEquals(noChannel.status, 500);
  assertEquals(noChannel.body.error, { code: "invalid_channel_receipt" });
  const noAttempt = await deliverPreparedMetaSend({
    rpc,
    prepared: { ...PREPARED, attempt_id: "" },
    message: "Hola",
    graphVersion: "v25.0",
    fetchImpl,
  });
  assertEquals(noAttempt, {
    status: 500,
    body: { ok: false, error: { code: "invalid_send_receipt" } },
  });
});

Deno.test("una foto va como enlace firmado; sin enlace, no sale", async () => {
  const { rpc } = fakeRpc();
  const { requests, fetchImpl } = fetchReturning(200, { message_id: "mid.foto" });
  const ok = await deliverPreparedMetaSend({
    rpc,
    prepared: { ...PREPARED, storage_path: "t/c/foto.jpg" },
    resolveImageUrl: () => Promise.resolve("https://firmado.example/foto.jpg"),
    graphVersion: "v25.0",
    fetchImpl,
  });
  assertEquals(ok.status, 200);
  assertEquals(JSON.parse(String(requests[0].init.body)).message, {
    attachment: { type: "image", payload: { url: "https://firmado.example/foto.jpg" } },
  });
  const missing = await deliverPreparedMetaSend({
    rpc,
    prepared: PREPARED,
    resolveImageUrl: () => Promise.resolve(null),
    graphVersion: "v25.0",
    fetchImpl,
  });
  assertEquals(missing.status, 503);
  assertEquals(missing.body.error, {
    code: "attachment_link_unavailable",
    message: "No se pudo preparar la foto para Meta.",
  });
});

Deno.test("un intento repetido nunca se vuelve a mandar", async () => {
  const { calls, rpc } = fakeRpc();
  const { requests, fetchImpl } = fetchReturning(200, { message_id: "x" });
  const result = await deliverPreparedMetaSend({
    rpc,
    prepared: {
      ...PREPARED,
      replayed: true,
      state: "provider_accepted",
      external_message_id: "mid.abc",
    },
    message: "Hola",
    graphVersion: "v25.0",
    fetchImpl,
  });
  assertEquals(requests.length, 0);
  assertEquals(result.status, 200);
  assertEquals(calls.map((call) => call.fn), ["finalize_meta_outbound_send"]);
  const failed = await deliverPreparedMetaSend({
    rpc,
    prepared: { ...PREPARED, replayed: true, state: "provider_rejected", error_code: "meta_10" },
    message: "Hola",
    graphVersion: "v25.0",
    fetchImpl,
  });
  assertEquals(failed.status, 409);
  assertEquals((failed.body.error as Record<string, unknown>).code, "meta_10");
});

Deno.test("si la aceptación no se puede guardar, se dice sin reenviar", async () => {
  const { rpc } = fakeRpc({
    accept_meta_outbound_attempt: { data: null, error: { code: "57014" } },
  });
  const { fetchImpl } = fetchReturning(200, { message_id: "mid.abc" });
  const result = await deliverPreparedMetaSend({
    rpc,
    prepared: PREPARED,
    message: "Hola",
    graphVersion: "v25.0",
    fetchImpl,
  });
  assertEquals(result.status, 202);
  assertEquals(result.body.persistence_pending, true);
  assertEquals(result.body.retry_safe, false);
  assert(String(JSON.stringify(result.body)).includes("acceptance_persistence_pending"));
});
