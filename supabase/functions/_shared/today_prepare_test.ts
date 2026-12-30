import { assertEquals } from "https://deno.land/std@0.168.0/testing/asserts.ts";
import { parseTodayTicket, prepareQuote, quotePrompt, quoteRequest } from "./today_prepare.ts";

const work = "0f0f0f0f-0000-4000-8000-000000000001";
const token = "a".repeat(64);
const answer = (value: unknown, stop = "end_turn") => ({
  stop_reason: stop,
  content: [{ type: "text", text: JSON.stringify(value) }],
});

Deno.test("un boleto mal hecho no parte nada", () => {
  assertEquals(parseTodayTicket({ work_id: work, token }), { workId: work, token });
  for (const bad of [null, {}, { work_id: "1", token }, { work_id: work, token: "corto" }]) {
    assertEquals(parseTodayTicket(bad), null);
  }
});

Deno.test("los servicios van una vez, antes del trabajo", () => {
  const request = quoteRequest({ pedido: "Cámara trasera", servicios: [{ id: "s1" }] });
  const system = request.system as { text: string; cache_control?: unknown }[];
  assertEquals(system[0].text, quotePrompt);
  assertEquals(system[1].text.includes('"s1"'), true);
  assertEquals(system[1].cache_control, { type: "ephemeral" });
  assertEquals(JSON.stringify(request.messages).includes("s1"), false);
});

Deno.test("devuelve lo que armó, sin comillas sueltas en el motivo", async () => {
  const lineas = [{ id: work, cantidad: 1, lado: "rear", puesto: true, por_que: "Lo pidió" }];
  const { result, failure } = await prepareQuote(
    () => Promise.resolve(answer({ lineas, falta_saber: [], no_puede: '""' })),
    {},
  );
  assertEquals(failure, null);
  assertEquals(result, { lineas, falta_saber: [], no_puede: "" });
});

Deno.test("una respuesta cortada o que no se entiende no deja nada", async () => {
  const cut = await prepareQuote(
    () => Promise.resolve(answer({ lineas: [] }, "max_tokens")),
    {},
  );
  assertEquals(cut.result, null);
  assertEquals(cut.failure !== null, true);
  const broken = await prepareQuote(
    () => Promise.resolve({ stop_reason: "end_turn", content: [{ type: "text", text: "no" }] }),
    {},
  );
  assertEquals(broken, { result: null, failure: "respuesta_invalida" });
});
