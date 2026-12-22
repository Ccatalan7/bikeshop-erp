import { assertEquals, assertRejects } from "jsr:@std/assert@1";
import {
  type ClaudeModelsRpc,
  ClaudeModelsUnavailableError,
  claudeRoutes,
  createClaudeModelsReader,
  noteClaudeCall,
  parseClaudeModels,
  splitAskedModel,
} from "./claude_models.ts";
import { isPricedClaudeModel } from "./claude_pricing.ts";

const map = (overrides: Record<string, unknown> = {}) => ({
  version: 1,
  models: {
    ...Object.fromEntries(claudeRoutes.map((route) => [route, "claude-haiku-5-5"])),
    ...overrides,
  },
  prices: {},
});

/// Una base que contesta lo que toca en cada llamada.
function base(...answers: unknown[]): { rpc: ClaudeModelsRpc; calls: unknown[][] } {
  const calls: unknown[][] = [];
  return {
    calls,
    rpc: (fn, args) => {
      calls.push([fn, args]);
      const answer = answers[Math.min(calls.length, answers.length) - 1];
      return answer instanceof Error
        ? Promise.reject(answer)
        : Promise.resolve({ data: answer ?? null, error: answer ? null : { code: "XX" } });
    },
  };
}

Deno.test("las rutas del código son las de la tabla", async () => {
  const sql = await Deno.readTextFile(
    new URL("../../migrations/20261222070000_claude_models_in_one_place.sql", import.meta.url),
  );
  const seeded = [
    ...sql.matchAll(/^ {2}\('([a-z_]+)', '[^']+', '(?:haiku|sonnet|opus|fable)', 'claude-/gmu),
  ]
    .map((match) => match[1]);
  assertEquals([...seeded].sort(), [...claudeRoutes].sort());
});

Deno.test("el mapa se lee entero o no se lee", () => {
  assertEquals(
    parseClaudeModels(map({ chat_review: "claude-opus-5-5" }))?.chat_review,
    "claude-opus-5-5",
  );
  assertEquals(parseClaudeModels(map({ chat_review: "gpt-5" })), null);
  assertEquals(parseClaudeModels(map({ chat_review: undefined })), null);
  assertEquals(parseClaudeModels({ ...map(), version: 2 }), null);
  assertEquals(parseClaudeModels(null), null);
});

Deno.test("con el mapa llega el precio de un modelo que el código no trae", () => {
  const rates = { input: 1, cacheWrite5m: 2, cacheWrite1h: 3, cacheRead: 1, output: 4 };
  assertEquals(isPricedClaudeModel("claude-haiku-77"), false);
  parseClaudeModels({ ...map(), prices: { "claude-haiku-77": rates } });
  assertEquals(isPricedClaudeModel("claude-haiku-77"), true);
});

Deno.test("un cambio llega en un minuto, y entre medio no se vuelve a preguntar", async () => {
  let clock = 0;
  const read = createClaudeModelsReader(() => clock);
  const { rpc, calls } = base(map(), map({ task_text: "claude-haiku-9" }));
  assertEquals((await read(rpc)).task_text, "claude-haiku-5-5");
  clock = 59_000;
  assertEquals((await read(rpc)).task_text, "claude-haiku-5-5");
  assertEquals(calls, [["claude_models_v1", {}]]);
  clock = 60_000;
  assertEquals((await read(rpc)).task_text, "claude-haiku-9");
  assertEquals(calls.length, 2);
});

Deno.test("si la base se corta sirve lo último que dijo; sin nada, falla", async () => {
  let clock = 0;
  const read = createClaudeModelsReader(() => clock);
  const { rpc, calls } = base(new Error("sin red"), map(), null);
  assertEquals((await read(rpc)).task_text, "claude-haiku-5-5");
  assertEquals(calls.length, 2, "se intenta dos veces");
  clock = 120_000;
  assertEquals((await read(rpc)).task_text, "claude-haiku-5-5");
  assertEquals(calls.length, 4);
  await assertRejects(
    () => createClaudeModelsReader()(base(null).rpc),
    ClaudeModelsUnavailableError,
  );
});

Deno.test("el modelo de una prueba sale del contexto antes de que Claude lo lea", () => {
  assertEquals(splitAskedModel({ a: 1, modelo: "claude-opus-5-6" }), {
    asked: "claude-opus-5-6",
    context: { a: 1 },
  });
  assertEquals(splitAskedModel({ a: 1, modelo: "otro" }), { asked: null, context: { a: 1 } });
  const context = { a: 1 };
  assertEquals(splitAskedModel(context).context === context, true);
  assertEquals(splitAskedModel(null), { asked: null, context: null });
});

Deno.test("anotar cómo salió una llamada nunca rompe nada", async () => {
  const { rpc, calls } = base(true);
  await noteClaudeCall(rpc, { route: "task_text", model: "claude-haiku-5-5" });
  await noteClaudeCall(rpc, { route: "task_text", model: "claude-haiku-5-5", error: "rechazo" });
  assertEquals(calls.map(([, args]) => args), [
    { p_route: "task_text", p_model: "claude-haiku-5-5", p_ok: true, p_code: null },
    { p_route: "task_text", p_model: "claude-haiku-5-5", p_ok: false, p_code: "rechazo" },
  ]);
  await noteClaudeCall(base(new Error("sin red")).rpc, { route: "task_text", model: "x" });
});
