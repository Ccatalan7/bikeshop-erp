import { assert, assertEquals } from "https://deno.land/std@0.168.0/testing/asserts.ts";
import type { ChatReviewErrorCode } from "./chat_review.ts";
import {
  agentOpenCheckOutputSchema,
  openCheckFacts,
  parseAgentOpenCheckResult,
  parseAgentOpenCheckTicket,
  runAgentOpenCheck,
} from "./agent_open_check.ts";

const TICKET = { checkId: "5e400000-0000-4000-8000-000000000001", token: "a".repeat(64) };
const FACTS = { pendientes: [{ id: "t1", titulo: "Corregir el modelo" }], mensajes: [] };

type Call = { fn: string; args: Record<string, unknown> };

function deps(options: {
  redeemed?: unknown;
  answer?: () => Promise<Record<string, unknown>>;
  finished?: unknown;
} = {}) {
  const calls: Call[] = [];
  const asked: Record<string, unknown>[] = [];
  return {
    calls,
    asked,
    deps: {
      model: "claude-haiku-5-5",
      effort: "medium",
      rpc: (fn: string, args: Record<string, unknown>) => {
        calls.push({ fn, args });
        return Promise.resolve({
          data: fn === "redeem_agent_open_check"
            ? ("redeemed" in options ? options.redeemed : { hechos: FACTS })
            : options.finished ?? { ok: true, seen: 1, closed: 1 },
          error: null,
        });
      },
      createMessage: (params: Record<string, unknown>) => {
        asked.push(params);
        return (options.answer ?? (() =>
          Promise.resolve({
            stop_reason: "end_turn",
            usage: { input_tokens: 1000, output_tokens: 200 },
            content: [{ type: "thinking" }, {
              type: "text",
              text:
                '{"pendientes":[{"id":"t1","estado":"hecho","prueba":"La ficha dice Trek Marlin 5","cuando":"2026-12-04 11:25","falta":""}]}',
            }],
            // deno-lint-ignore no-explicit-any
          })))() as any;
      },
    },
  };
}

Deno.test("sólo acepta un boleto bien formado", () => {
  assertEquals(
    parseAgentOpenCheckTicket({ check_id: TICKET.checkId, token: TICKET.token })?.checkId,
    TICKET.checkId,
  );
  for (
    const bad of [
      null,
      [],
      {},
      { check_id: "1", token: TICKET.token },
      { check_id: TICKET.checkId, token: "corta" },
      // Un boleto de la lectura de un chat es otra cosa.
      { review_id: TICKET.checkId, token: TICKET.token },
    ]
  ) {
    assertEquals(parseAgentOpenCheckTicket(bad), null);
  }
});

Deno.test("pregunta con los hechos y entrega lo que vio, con su costo", async () => {
  const run = deps();
  const outcome = await runAgentOpenCheck(run.deps, TICKET);
  assertEquals(outcome, { state: "done", seen: 1, closed: 1 });
  const params = run.asked[0];
  assertEquals(params.model, "claude-haiku-5-5");
  assert(JSON.stringify(params.messages).includes("Corregir el modelo"));
  // Ni presupuesto de razonamiento ni temperatura: el modelo los rechaza.
  for (const key of ["thinking", "temperature", "top_p", "top_k", "tool_choice"]) {
    assert(!(key in params), key);
  }
  assertEquals(
    // deno-lint-ignore no-explicit-any
    (params.output_config as any).format.schema,
    agentOpenCheckOutputSchema,
  );
  const finish = run.calls.find((call) => call.fn === "finish_agent_open_check")!;
  assertEquals(finish.args.p_error_code, null);
  // 1.000 de entrada a US$0,10 y 200 de salida a US$0,50 por millón.
  assertEquals(finish.args.p_cost_usd, 0.0002);
  assertEquals(finish.args.p_model, "claude-haiku-5-5");
});

Deno.test("la base puede pedir otro modelo para comparar; un nombre raro usa el de siempre", async () => {
  const opus = deps({ redeemed: { hechos: FACTS, modelo: "claude-opus-5-5" } });
  await runAgentOpenCheck(opus.deps, TICKET);
  assertEquals(opus.asked[0].model, "claude-opus-5-5");
  const other = deps({ redeemed: { hechos: FACTS, modelo: "otro-modelo" } });
  await runAgentOpenCheck(other.deps, TICKET);
  assertEquals(other.asked[0].model, "claude-haiku-5-5");
});

Deno.test("un boleto que ya no sirve no gasta nada", async () => {
  const run = deps({ redeemed: null });
  assertEquals(await runAgentOpenCheck(run.deps, TICKET), { state: "ignored" });
  assertEquals(run.asked.length, 0);
  assertEquals(run.calls.length, 1);
});

Deno.test("lo que falla queda como falla, con su motivo", async () => {
  const cases: [() => Promise<Record<string, unknown>>, ChatReviewErrorCode][] = [
    [() => Promise.resolve({ stop_reason: "refusal", content: [] }), "rechazo"],
    [() => Promise.resolve({ stop_reason: "max_tokens", content: [] }), "respuesta_cortada"],
    [
      () => Promise.resolve({ stop_reason: "schema_enforcement_failed", content: [] }),
      "respuesta_invalida",
    ],
    [
      () =>
        Promise.resolve({ stop_reason: "end_turn", content: [{ type: "text", text: "no sé" }] }),
      "respuesta_invalida",
    ],
    [() => Promise.reject(Object.assign(new Error("x"), { status: 529 })), "proveedor_caido"],
  ];
  for (const [answer, code] of cases) {
    const run = deps({ answer });
    assertEquals(await runAgentOpenCheck(run.deps, TICKET), { state: "failed", code });
    assertEquals(
      run.calls.find((call) => call.fn === "finish_agent_open_check")!.args.p_error_code,
      code,
    );
  }
});

Deno.test("sin la clave de Claude lo dice y no deja el boleto colgando", async () => {
  const run = deps();
  assertEquals(
    await runAgentOpenCheck({ ...run.deps, createMessage: null }, TICKET),
    { state: "failed", code: "sin_configuracion" },
  );
});

Deno.test("descarta lo que no viene con la forma pedida", () => {
  assertEquals(parseAgentOpenCheckResult("nada"), null);
  assertEquals(parseAgentOpenCheckResult("[]"), null);
  assertEquals(parseAgentOpenCheckResult('{"otra": 1}'), null);
  assertEquals(parseAgentOpenCheckResult('{"pendientes": [1, null, {"id": "a"}]}'), {
    pendientes: [{ id: "a" }],
  });
});

Deno.test("de lo que dejó Claude va sólo el título: el detalle pedía de más", () => {
  assertEquals(
    openCheckFacts({
      ahora: "2026-12-16 17:00",
      pendientes: [
        { id: "a", titulo: "Corregir", detalle: "y avisarle", lo_dejo: "Claude" },
        { id: "b", titulo: "FRENOS", detalle: "pedir pastillas", lo_dejo: "una persona" },
      ],
    }),
    {
      ahora: "2026-12-16 17:00",
      pendientes: [
        { id: "a", titulo: "Corregir", lo_dejo: "Claude" },
        { id: "b", titulo: "FRENOS", detalle: "pedir pastillas", lo_dejo: "una persona" },
      ],
    },
  );
  assertEquals(openCheckFacts(null), null);
  assertEquals(openCheckFacts({ mensajes: [] }), { mensajes: [] });
});
