import { assertEquals, assertRejects, assertThrows } from "jsr:@std/assert@1";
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

/// Las rutas que siembran las migraciones: la primera y las que se agregaron
/// después, cada una en la migración de su función.
async function seededRoutes(): Promise<string[]> {
  const folder = new URL("../../migrations/", import.meta.url);
  const routes = new Set<string>();
  for await (const entry of Deno.readDir(folder)) {
    if (!entry.name.endsWith(".sql") || entry.name < "20261222070000") continue;
    const sql = await Deno.readTextFile(new URL(entry.name, folder));
    for (const insert of sql.matchAll(/insert into public\.claude_model_routes\b[^;]*;/gu)) {
      for (
        const row of insert[0].matchAll(
          /\(\s*'([a-z_]+)',\s*'[^']+',\s*'(?:haiku|sonnet|opus|fable)'/gu,
        )
      ) {
        routes.add(row[1]);
      }
    }
  }
  return [...routes].sort();
}

Deno.test("las rutas del código son las de la tabla", async () => {
  assertEquals(await seededRoutes(), [...claudeRoutes].sort());
});

/// Los archivos de las funciones, sin las pruebas.
async function* sources(folder: URL): AsyncGenerator<URL> {
  for await (const entry of Deno.readDir(folder)) {
    if (entry.isDirectory) yield* sources(new URL(`${entry.name}/`, folder));
    else if (entry.name.endsWith(".ts") && !entry.name.endsWith("_test.ts")) {
      yield new URL(entry.name, folder);
    }
  }
}

// Un modelo escrito en una función no cambia cuando cambia la tabla: hasta el
// 2026-12-22 había que buscarlo en siete lugares. La lista de precios sí los
// nombra, porque es de precios.
Deno.test("ninguna función nombra un modelo a mano", async () => {
  const named: string[] = [];
  for await (const file of sources(new URL("../", import.meta.url))) {
    if (file.pathname.endsWith("/_shared/claude_pricing.ts")) continue;
    const found = (await Deno.readTextFile(file)).match(/["'`]claude-[a-z]+-\d[\d-]*["'`]/gu);
    if (found) named.push(`${file.pathname.split("/functions/")[1]}: ${found.join(", ")}`);
  }
  assertEquals(named, []);
});

Deno.test("cada función lee su modelo, y un mapa ajeno no se lee", () => {
  assertEquals(
    parseClaudeModels(map({ chat_review: "claude-opus-5-5" }))?.chat_review,
    "claude-opus-5-5",
  );
  assertEquals(parseClaudeModels({ ...map(), version: 2 }), null);
  assertEquals(parseClaudeModels({ version: 1, models: {}, prices: {} }), null);
  assertEquals(parseClaudeModels(null), null);
});

// Una ruta nueva viaja con el código de todas las funciones: si alguna se
// publica antes que su migración, no puede botar al asistente.
Deno.test("una ruta que la base no trae falla sólo a quien la usa", () => {
  for (const missing of ["gpt-5", undefined]) {
    const models = parseClaudeModels(map({ transfer_receipt: missing }))!;
    assertEquals(models.assistant_fast, "claude-haiku-5-5");
    const { chat_review } = models;
    assertEquals(chat_review, "claude-haiku-5-5");
    assertThrows(() => models.transfer_receipt, ClaudeModelsUnavailableError);
  }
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
