import { assertEquals } from "https://deno.land/std@0.168.0/testing/asserts.ts";
import {
  CHAT_REVIEW_DEFAULT_MODEL,
  chatReviewCostUsd,
  chatReviewErrorCode,
  type ChatReviewMessage,
  chatReviewOutputSchema,
  chatReviewUsage,
  parseChatReviewResult,
  parseChatReviewTicket,
  runChatReview,
} from "./chat_review.ts";

const REVIEW_ID = "9f032600-0000-4000-8000-000000000001";
const TOKEN = "a".repeat(64);
const TICKET = { reviewId: REVIEW_ID, token: TOKEN };

type Call = { fn: string; args: Record<string, unknown> };

function fakeRpc(redeemed: unknown) {
  const calls: Call[] = [];
  const rpc = (fn: string, args: Record<string, unknown>) => {
    calls.push({ fn, args });
    if (fn === "redeem_chat_review") return Promise.resolve({ data: redeemed, error: null });
    return Promise.resolve({ data: { ok: true, saved: 1, dropped: 0 }, error: null });
  };
  return { calls, rpc };
}

const CONTEXT = { review_id: REVIEW_ID, mensajes: [], trabajos: [] };

function answer(text: string, stop_reason = "end_turn"): ChatReviewMessage {
  return {
    stop_reason,
    content: [{ type: "text", text }],
    usage: {
      input_tokens: 5000,
      output_tokens: 1000,
      cache_read_input_tokens: 2000,
      cache_creation_input_tokens: 0,
    },
  };
}

Deno.test("a ticket is a review uuid and 64 hex characters", () => {
  assertEquals(parseChatReviewTicket({ review_id: REVIEW_ID, token: TOKEN }), TICKET);
  assertEquals(parseChatReviewTicket({ review_id: "x", token: TOKEN }), null);
  assertEquals(parseChatReviewTicket({ review_id: REVIEW_ID, token: "abc" }), null);
  assertEquals(parseChatReviewTicket([REVIEW_ID, TOKEN]), null);
  assertEquals(parseChatReviewTicket(null), null);
});

Deno.test("a failed call is filed by status, and a 400 about credits is no balance", () => {
  assertEquals(
    chatReviewErrorCode({ status: 400, message: "Your credit balance is too low" }),
    "sin_saldo",
  );
  assertEquals(chatReviewErrorCode({ status: 402, message: "" }), "sin_saldo");
  assertEquals(
    chatReviewErrorCode({ status: 401, message: "invalid x-api-key" }),
    "clave_invalida",
  );
  assertEquals(chatReviewErrorCode({ status: 404, message: "model" }), "modelo_no_disponible");
  assertEquals(chatReviewErrorCode({ status: 429, message: "" }), "limite");
  assertEquals(chatReviewErrorCode({ status: 529, message: "overloaded" }), "proveedor_caido");
  assertEquals(chatReviewErrorCode({ status: 400, message: "bad schema" }), "peticion_invalida");
  assertEquals(chatReviewErrorCode(new Error("fetch failed")), "sin_conexion");
});

Deno.test("the cost uses the model's prices and is empty for an unknown model", () => {
  const usage = chatReviewUsage({
    input_tokens: 5000,
    output_tokens: 1000,
    cache_read_input_tokens: 2000,
    cache_creation_input_tokens: 1000,
  });
  // 5000×4 + 1000×20 + 2000×0.2 + 1000×5 = 45 400 por millón.
  assertEquals(chatReviewCostUsd("claude-opus-5-5", usage), 0.0454);
  assertEquals(chatReviewCostUsd("some-other-model", usage), null);
  assertEquals(chatReviewUsage({ input_tokens: -3, output_tokens: "9" }).input_tokens, 0);
});

Deno.test("only an object with a summary and a list of actions is a result", () => {
  assertEquals(parseChatReviewResult('{"resumen":"ok","acciones":[]}'), {
    resumen: "ok",
    acciones: [],
  });
  assertEquals(parseChatReviewResult('{"resumen":"ok","acciones":[1,{"tipo":"tarea"}]}'), {
    resumen: "ok",
    acciones: [{ tipo: "tarea" }],
  });
  assertEquals(parseChatReviewResult('{"acciones":[]}'), null);
  assertEquals(parseChatReviewResult("no es json"), null);
});

Deno.test("every action field is required, so the schema stays strict", () => {
  const item = chatReviewOutputSchema.properties.acciones.items;
  assertEquals([...item.required].sort(), Object.keys(item.properties).sort());
  assertEquals(item.additionalProperties, false);
  assertEquals(chatReviewOutputSchema.additionalProperties, false);
});

Deno.test("an unredeemable ticket asks nothing of Claude and finishes nothing", async () => {
  const { calls, rpc } = fakeRpc(null);
  let asked = false;
  const outcome = await runChatReview({
    rpc,
    createMessage: () => {
      asked = true;
      return Promise.resolve(answer("{}"));
    },
    model: CHAT_REVIEW_DEFAULT_MODEL,
    effort: "high",
  }, TICKET);
  assertEquals(outcome, { state: "ignored" });
  assertEquals(asked, false);
  assertEquals(calls.map((call) => call.fn), ["redeem_chat_review"]);
});

Deno.test("a review asks for the structured answer and hands it to the database", async () => {
  const { calls, rpc } = fakeRpc(CONTEXT);
  let params: Record<string, unknown> = {};
  const result = {
    resumen: "Aprobó el presupuesto.",
    acciones: [{ tipo: "aprobacion_presupuesto" }],
  };
  const outcome = await runChatReview({
    rpc,
    createMessage: (sent) => {
      params = sent;
      return Promise.resolve(answer(JSON.stringify(result)));
    },
    model: "claude-opus-5-5",
    effort: "high",
  }, TICKET);

  assertEquals(outcome, { state: "done", saved: 1, dropped: 0 });
  assertEquals(params.model, "claude-opus-5-5");
  assertEquals(params.tool_choice, undefined);
  assertEquals(params.output_config, {
    effort: "high",
    format: { type: "json_schema", schema: chatReviewOutputSchema },
  });
  const finish = calls.find((call) => call.fn === "finish_chat_review");
  assertEquals(finish?.args.p_review_id, REVIEW_ID);
  assertEquals(finish?.args.p_result, result);
  assertEquals(finish?.args.p_error_code, null);
  assertEquals(finish?.args.p_cost_usd, 0.0404);
});

Deno.test("no balance is filed as a failed review, not swallowed", async () => {
  const { calls, rpc } = fakeRpc(CONTEXT);
  const outcome = await runChatReview({
    rpc,
    createMessage: () =>
      Promise.reject({ status: 400, message: "Your credit balance is too low to access the API" }),
    model: "claude-opus-5-5",
    effort: "high",
  }, TICKET);
  assertEquals(outcome, { state: "failed", code: "sin_saldo" });
  const finish = calls.find((call) => call.fn === "finish_chat_review");
  assertEquals(finish?.args.p_error_code, "sin_saldo");
  assertEquals(finish?.args.p_result, {});
});

Deno.test("a missing key, a refusal, a cut answer and bad JSON each fail with their code", async () => {
  const cases: [ChatReviewMessage | null, string][] = [
    [null, "sin_configuracion"],
    [answer("", "refusal"), "rechazo"],
    [answer('{"resumen":"a"', "max_tokens"), "respuesta_cortada"],
    [answer("no es json"), "respuesta_invalida"],
  ];
  for (const [message, code] of cases) {
    const { calls, rpc } = fakeRpc(CONTEXT);
    const outcome = await runChatReview({
      rpc,
      createMessage: message ? () => Promise.resolve(message) : null,
      model: "claude-opus-5-5",
      effort: "high",
    }, TICKET);
    assertEquals(outcome.code, code);
    assertEquals(
      calls.find((call) => call.fn === "finish_chat_review")?.args.p_error_code,
      code,
    );
  }
});
