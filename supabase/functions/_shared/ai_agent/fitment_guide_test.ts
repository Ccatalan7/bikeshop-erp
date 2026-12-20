import { assert, assertEquals, assertMatch, assertThrows } from "jsr:@std/assert@1";
import type { AgentAuthority, JsonValue } from "./contracts.ts";
import { InvestigationEvidence } from "./data_tools.ts";
import { fitmentGuide } from "./fitment_guide_data.ts";
import { destination, generateGuide } from "./fitment_guide_source.ts";
import { createSupabaseAgentToolExecutor } from "./tool_executor.ts";
import { createDefaultAgentToolRegistry, ToolRegistryError } from "./tool_registry.ts";

const authority: AgentAuthority = {
  tenantId: "22222222-2222-4222-8222-222222222222",
  userId: "11111111-1111-4111-8111-111111111111",
  role: "admin",
  permissions: {},
  capabilities: ["ai.read.operational"],
  authorityFingerprint: "a".repeat(64),
};
const name = "read_fitment_guide";
const registry = createDefaultAgentToolRegistry();
const executor = createSupabaseAgentToolExecutor({
  rpc: () => {
    throw new Error("La guía no usa RPC");
  },
});
const call = (topics: JsonValue) => ({ id: "fitment", name, arguments: { topics } });
const run = (topics: JsonValue) =>
  executor.execute(call(topics), authority, new AbortController().signal);

Deno.test("la guía instalada corresponde a las páginas públicas del wiki", async () => {
  assert(
    (await Deno.readTextFile(destination)) === await generateGuide(),
    "Regenera desde supabase/functions con deno run --allow-read --allow-write=_shared/ai_agent/fitment_guide_data.ts _shared/ai_agent/fitment_guide_source.ts",
  );
  for (const key of ["modelo-vinabike", "bike-matrix-vs-vinabike"]) {
    assert(!Object.hasOwn(fitmentGuide, key));
  }
  for (const body of Object.values(fitmentGuide)) {
    assert(body.startsWith("# "));
    assert(
      !/## (?:En Vinabike|Fuentes)|claves_producto|mechanic_jobs|whatsapp|\btrabajos en un año\b|[.]dart|[.]sql|[.]md\b|https?:/i
        .test(body),
    );
  }
  assertMatch(fitmentGuide["palabras-del-taller"], /Cambio trasero → cambio, pata de cambio/);
  assertMatch(fitmentGuide["palabras-del-taller"], /Patilla del cambio → postiza/);
});

Deno.test("sólo uno a tres temas del índice y nunca una ruta", async () => {
  assert(registry.advertisedFor(authority).some((t) => t.name === name));
  assert(!registry.advertisedFor({ ...authority, capabilities: [] }).some((t) => t.name === name));
  registry.validateProviderCall(call(["cadenas"]), authority);
  for (
    const bad of [
      [],
      ["../cadenas"],
      ["cadenas", "modelo-vinabike"],
      ["constructor"],
      "cadenas",
      Object.keys(fitmentGuide).slice(0, 4),
    ]
  ) {
    assertThrows(() => registry.validateProviderCall(call(bad), authority), ToolRegistryError);
    assert(!(await run(bad)).succeeded);
  }
});

Deno.test("los tres capítulos mayores caben completos y no confirman cifras del taller", async () => {
  const size = (value: string) => new TextEncoder().encode(JSON.stringify(value)).length;
  const topics = Object.entries(fitmentGuide).sort((a, b) => size(b[1]) - size(a[1])).slice(0, 3)
    .map(([k]) => k);
  const answer = await run(topics);
  assert(answer.succeeded && answer.outputBytes < 48 * 1024);
  assertEquals(answer.result.resultCount, 3);
  assertEquals(answer.result.hasMore, false);
  assertEquals(
    JSON.parse(answer.outputText).items.map((it: { topic: string }) => it.topic),
    topics,
  );
  assert(!answer.outputText.includes(authority.tenantId));
  const evidence = new InvestigationEvidence([], "Había 71 unidades");
  evidence.record(call(topics), answer);
  assert(evidence.review("Tenemos 71 unidades")?.echo);
});

Deno.test("la guía separa las familias de doce velocidades y la excepción por código", async () => {
  const answer = await run(["nucleos-y-cassettes", "cadenas", "nucleos-y-cassettes"]);
  assertEquals(answer.result.resultCount, 2);
  const guide = JSON.parse(answer.outputText).items[0].guide;
  assertMatch(guide, /NX y SX.*HG de 8 a 10/);
  assertMatch(guide, /GX, X01, XX1.*\| XD \|/);
  assertMatch(guide, /T-Type.*XS-1270.*HG de 8 a 10/);
  assertMatch(guide, /separador de 1,85 mm/);
});
