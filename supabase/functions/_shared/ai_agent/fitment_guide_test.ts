import { assert, assertEquals, assertMatch, assertThrows } from "jsr:@std/assert@1";
import type { AgentAuthority, JsonObject, JsonValue } from "./contracts.ts";
import { InvestigationEvidence } from "./data_tools.ts";
import { fitmentGuide } from "./fitment_guide_data.ts";
import { destination, generateGuide } from "./fitment_guide_source.ts";
import { agentToolStatusLabel } from "./run_events.ts";
import { createSupabaseUserDataClient } from "./supabase_user_data.ts";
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

const bikeId = "33333333-3333-4333-8333-333333333333";
const fitCall = (args: JsonObject) => ({ id: "fit", name: "what_fits", arguments: args });
const piece = { family: "tube", matches: 0, confirmed: 0, in_stock: 0, undecided: 0 };
const product = (verdict: string, stock = 1) => ({
  product_id: crypto.randomUUID(),
  name: "Repuesto de prueba",
  verdict,
  price: 12345,
  stock,
});

async function fit(
  args: JsonObject,
  parts: JsonObject[],
  bike: JsonObject | null = null,
  who = authority,
) {
  const calls: JsonObject[] = [];
  const execution = await createSupabaseAgentToolExecutor({
    rpc(name, parameters) {
      calls.push({ name, parameters });
      return Promise.resolve({
        bike_id: parameters.p_bike_id,
        family: parameters.p_family,
        bike,
        parts,
      });
    },
  }).execute(fitCall(args), who, new AbortController().signal);
  return { ...execution, calls, visible: JSON.parse(execution.outputText) };
}

Deno.test("what_fits resume sólo piezas con datos y conserva el lado sin mostrar identificadores", async () => {
  const x = await fit({ bikeId }, [
    { ...piece, takes: "Aro 29", matches: 3, in_stock: 1, side: "front" },
    { ...piece, family: "chain", missing: ["Piñones atrás"], ask: "¿Cuántos piñones tiene?" },
    { ...piece, family: "rotor", takes: "160 mm", side: "rear" },
  ]);
  assertEquals(x.calls, [{
    name: "bike_fit_board_v1",
    parameters: {
      p_bike_id: bikeId,
      p_family: null,
      p_told: null,
      p_products: null,
    },
  }]);
  assert(x.succeeded);
  assertEquals(x.result.authorityTenantId, authority.tenantId);
  assertEquals(x.result.resultCount, 2);
  assertEquals(x.visible.items, [
    { part: "Cámara", takes: "Aro 29", matches: 3, confirmed: 0, in_stock: 1, side: "adelante" },
    {
      part: "Disco de freno",
      takes: "160 mm",
      matches: 0,
      confirmed: 0,
      in_stock: 0,
      side: "atrás",
    },
  ]);
  assert(x.visible.scope.covers.includes("stock"));
  assert(!x.outputText.includes(bikeId) && !x.outputText.includes(authority.tenantId));
});

Deno.test("what_fits traduce la bici contada y distingue los motores por el largo del eje", async () => {
  const args = {
    model: "Prueba Cerro",
    wheel: "29",
    tire: "29x2.25",
    part: "Motor",
    facts: {
      valvula: "presta",
      transmision: "3x7",
      freno: "disco hidráulico",
      discoMm: 160,
      anclajeDisco: "6 pernos",
      hoyos: 32,
      nucleo: "Shimano HG",
      anchoCajaMm: 73,
      puntaEje: "cuadrado JIS",
      largoEjeMm: null,
      roscaPedal: "9/16",
      manubrioCentroMm: 31.8,
      manubrioPunoMm: 22.2,
      tuboHorquilla: "recto 1 1/8",
      tijaMm: 30.9,
      formaPastilla: "B01S",
      tipoBici: "MTB",
    },
  };
  registry.validateProviderCall(fitCall(args), authority);
  const knows = { label: "Ancho de la caja", says: "73 mm", from: "Lo que dijo", sure: false };
  const ask = "¿Cuánto mide el eje?";
  const mark = { label: "Largo del eje", who: "bike", says: "missing", has: "118 mm" };
  const x = await fit(registry.repairedCall(fitCall(args)).arguments, [{
    ...piece,
    family: "bottom_bracket",
    ask,
    missing: [mark.label],
    knows: [{ ...knows, job: "oculto" }],
    matches: 2,
    in_stock: 1,
    products: [
      { ...product("matches", 0), marks: [{ ...mark, has: "127,5 mm" }] },
      {
        ...product("matches"),
        sku: "oculto",
        image_url: "oculto",
        marks: [
          { label: knows.label, says: "yes" },
          mark,
        ],
      },
    ],
  }], { name: args.model, model_id: bikeId });
  assertEquals(x.calls[0].parameters, {
    p_bike_id: null,
    p_family: "bottom_bracket",
    p_products: null,
    p_told: {
      model: args.model,
      wheel: args.wheel,
      tire: args.tire,
      facts: {
        valveType: "presta",
        drivetrainConfig: "3x7",
        brakeType: "hydraulic_disc",
        rotorSizeMm: 160,
        rotorMount: "six_bolt",
        spokeHoles: 32,
        freehubType: "shimano_hg",
        bbShellWidthMm: 73,
        spindleInterface: "square_jis",
        pedalThread: "9/16",
        handlebarClampMm: 31.8,
        controlsBarDiameterMm: 22.2,
        steererFit: "straight_1_1_8",
        seatpostDiameterMm: 30.9,
        brakePadShape: "B01S",
        bikeType: "mountain",
      },
    },
  });
  assertEquals(x.visible.bike, { name: args.model });
  const row = x.visible.items[0];
  assertEquals(row.ask, ask);
  assertEquals(row.missing, [mark.label]);
  assertEquals(row.knows, [knows]);
  assertEquals(row.products[0], {
    name: "Repuesto de prueba",
    stock: 1,
    price: 12345,
    verdict: "debería irle, sin confirmar",
    marks: [{ ...mark, says: "falta el dato", who: "bici" }],
  });
  assertEquals(row.products[1].marks[0].has, "127,5 mm");
  assert(!x.outputText.includes("oculto"));
});

Deno.test("what_fits conserva los motivos incluso al preguntar por productos que no van", async () => {
  const mark = { label: "Válvula", says: "no", has: "Auto", solve: "Busca una francesa." };
  const products = ["fits", "conditional", "unknown", "differs", "no", "conflict"].map((v) => ({
    ...product(v),
    marks: v === "no"
      ? [mark]
      : v === "conditional"
      ? [{ label: "Válvula", says: "with", has: "Francesa" }]
      : [],
  }));
  const productIds = products.map((p) => p.product_id);
  const parts = [{ ...piece, products, matches: 2, confirmed: 1, in_stock: 2, undecided: 2 }];
  const x = await fit({ bikeId, productIds }, parts);
  assertEquals(x.calls[0].parameters, {
    p_bike_id: bikeId,
    p_told: null,
    p_family: null,
    p_products: productIds,
  });
  const row = x.visible.items[0];
  assertEquals(row.products.map((p: JsonObject) => p.verdict), [
    "le va, confirmado",
    "requiere una condición",
    "falta información",
    "no coincide con lo que se sabe",
    "no le va",
    "hay datos contradictorios",
  ]);
  assertEquals(row.products[1].marks, [{
    label: "Válvula",
    says: "con condición",
    has: "Francesa",
  }]);
  assertEquals(row.products[4].marks, [{ ...mark, says: "no coincide" }]);
  assertEquals(row.omitted, 0);
  assert(!productIds.some((id) => x.outputText.includes(id)));
  assert(!(await fit({ bikeId, productIds: productIds.slice(1) }, parts)).succeeded);
});

Deno.test("what_fits conserva los modelos posibles aunque no haya piezas que resumir", async () => {
  const x = await fit({ model: "Cerro" }, [piece], {
    could_be: [{ model_id: bikeId, name: "Cerro 3", sure: false }, {
      name: "Cerro 4",
      sure: false,
    }],
  });
  assert(x.succeeded && x.result.status === "verifiedEmpty");
  assertEquals(x.visible.bike, { could_be: ["Cerro 3", "Cerro 4"] });
  assert(!x.outputText.includes(bikeId));
});

Deno.test("what_fits prioriza todas las existencias, suma 12 más y cuenta el recorte de la base", async () => {
  const products = Array.from({ length: 60 }, (_, i) => ({
    ...product("matches", i < 40 ? 0 : 1),
    name: `Opción ${i}`,
    image_url: "x".repeat(1000),
  }));
  const args = { facts: { valvula: "presta" }, part: "Cámara" };
  registry.validateProviderCall(fitCall(args), authority);
  const row = { ...piece, matches: 67, in_stock: 20, products };
  const x = await fit(args, [row]);
  assert(x.succeeded && x.result.hasMore && x.outputBytes < 48 * 1024);
  const shown = x.visible.items[0];
  assertEquals(shown.products.length, 32);
  assertEquals(shown.products[0].name, "Opción 40");
  assertEquals(shown.products[20].name, "Opción 0");
  assertEquals(shown.omitted, 35);
  const marks = Array(5).fill({ label: "Dato", says: "missing", has: "ñ".repeat(230) });
  const large = await fit(args, [{ ...row, products: products.map((p) => ({ ...p, marks })) }]);
  assertEquals(large.failureCode, "tool_output_too_large");
});

Deno.test("what_fits valida antes de consultar y exige permiso operativo", async () => {
  for (
    const args of <JsonObject[]> [
      {},
      { facts: {} },
      { model: "  " },
      { bikeId, model: "Cerro" },
      { bikeId: "x".repeat(36) },
      { wheel: "29", part: "otra" },
      { bikeId, productIds: [null] },
      { bikeId, productIds: Array(11).fill(bikeId) },
      { facts: { transmision: "3x15" } },
      { facts: { discoMm: 161 } },
      { facts: { tijaMm: 35 } },
      { facts: { valvula: "presta", inventado: 1 } },
      { tire: "29x2.25", tenantId: bikeId },
    ]
  ) {
    assertThrows(() => registry.validateProviderCall(fitCall(args), authority), ToolRegistryError);
    const x = await fit(args, []);
    assertEquals(x.failureCode, "tool_arguments_invalid");
    assertEquals(x.calls, []);
  }
  const denied = { ...authority, capabilities: [] };
  assert(!registry.advertisedFor(denied).some((t) => t.name === "what_fits"));
  assertThrows(() => registry.validateProviderCall(fitCall({ bikeId }), denied), ToolRegistryError);
  const blocked = await fit({ bikeId }, [], null, denied);
  assert(!blocked.succeeded && !blocked.calls.length);
  assertMatch(agentToolStatusLabel("what_fits"), /repuestos/);
});

Deno.test("what_fits devuelve errores corregibles sin filtrar otros mensajes de la base", async () => {
  for (
    const [code, message, field] of [
      ["22023", "bike_fact_not_valid: rotorSizeMm", "facts.discoMm"],
      ["22023", "bike_not_described", "modelo"],
      ["P0002", "bike_not_found", "bikeId"],
      ["P0002", "otro error", ""],
    ]
  ) {
    const client = createSupabaseUserDataClient({
      supabaseUrl: "https://example.invalid",
      publishableKey: "prueba",
      authorization: "Bearer caller.jwt.value",
      fetchImpl: () => Promise.resolve(Response.json({ code, message }, { status: 400 })),
    });
    const x = await createSupabaseAgentToolExecutor(client).execute(
      fitCall({ bikeId }),
      authority,
      new AbortController().signal,
    );
    assertEquals(x.failureCode, field ? "tool_arguments_invalid" : "tool_source_unavailable");
    if (field) assert(JSON.parse(x.outputText).reason.includes(field));
    assert(!x.outputText.includes(message));
  }
});
