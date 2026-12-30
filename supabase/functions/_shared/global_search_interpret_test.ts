import { assert, assertEquals } from "https://deno.land/std@0.168.0/testing/asserts.ts";
import {
  allowedKinds,
  catalogText,
  chileToday,
  type InterpretMessage,
  parseInterpretOutput,
  parseInterpretRequest,
  runGlobalSearchInterpret,
} from "./global_search_interpret.ts";

const TENANT = "5ea70000-0000-4000-8000-000000000001";
const destinations = [
  { key: "menu:/accounting/months", title: "Resultado del mes", module: "Contabilidad" },
  { key: "menu:/accounting/expenses", title: "Gastos", module: "Contabilidad" },
];

function request(query = "lo que le pago a la dueña del local") {
  const parsed = parseInterpretRequest({ tenant_id: TENANT, query, destinations });
  assert(parsed);
  return parsed;
}

function answer(data: unknown, stop = "end_turn"): InterpretMessage {
  return {
    stop_reason: stop,
    content: [{ type: "text", text: JSON.stringify(data) }],
    usage: { input_tokens: 120, output_tokens: 40, cache_read_input_tokens: 900 },
  };
}

const keys = new Set(destinations.map((d) => d.key));

Deno.test("una petición con forma rara no se lee", () => {
  assertEquals(parseInterpretRequest(null), null);
  assertEquals(parseInterpretRequest({ tenant_id: "x", query: "arriendo", destinations }), null);
  assertEquals(parseInterpretRequest({ tenant_id: TENANT, query: "ab", destinations }), null);
  assertEquals(
    parseInterpretRequest({ tenant_id: TENANT, query: "x".repeat(161), destinations }),
    null,
  );
  assertEquals(
    parseInterpretRequest({
      tenant_id: TENANT,
      query: "arriendo",
      destinations: [{ key: "javascript:alert(1)", title: "x" }],
    }),
    null,
  );
});

Deno.test("la lectura sale en la gramática del buscador", () => {
  const result = parseInterpretOutput(
    JSON.stringify({
      destino: null,
      busqueda: {
        clase: "expense",
        palabras: "Arriendo",
        mes: 12,
        anio: 2026,
        monto: null,
        estado: null,
        confianza: "alta",
      },
    }),
    { keys, kinds: allowedKinds(true), query: "lo que le pago a la dueña del local" },
  );
  assertEquals(result?.search, {
    text: "gastos arriendo diciembre 2026",
    kind: "expense",
    confidence: "alta",
  });
  assertEquals(result?.destination, null);
});

Deno.test("un monto y un estado se escriben como los entiende el buscador", () => {
  const result = parseInterpretOutput(
    JSON.stringify({
      destino: null,
      busqueda: {
        clase: "purchase",
        palabras: "",
        mes: null,
        anio: null,
        monto: 123450,
        estado: "por_pagar",
        confianza: "media",
      },
    }),
    { keys, kinds: allowedKinds(true), query: "la factura de ciento veinte mil que debo" },
  );
  assertEquals(result?.search?.text, "compras $123.450 por pagar");
});

Deno.test("sin finanzas, una lectura de gastos se cae", () => {
  const result = parseInterpretOutput(
    JSON.stringify({
      destino: null,
      busqueda: {
        clase: "expense",
        palabras: "arriendo",
        mes: null,
        anio: null,
        monto: null,
        estado: null,
        confianza: "alta",
      },
    }),
    { keys, kinds: allowedKinds(false), query: "lo del arriendo" },
  );
  assertEquals(result, null);
  assert(!allowedKinds(false).includes("expense"));
  assert(!allowedKinds(false).includes("bank"));
  assert(allowedKinds(false).includes("customer"));
});

Deno.test("una pantalla fuera del catálogo de esta persona se cae", () => {
  const result = parseInterpretOutput(
    JSON.stringify({
      destino: { clave: "menu:/hr/payroll", confianza: "alta" },
      busqueda: null,
    }),
    { keys, kinds: allowedKinds(true), query: "cuanto se paga de sueldos" },
  );
  assertEquals(result, null);
});

Deno.test("repetir lo que ya no encontró nada no ayuda", () => {
  const result = parseInterpretOutput(
    JSON.stringify({
      destino: null,
      busqueda: {
        clase: null,
        palabras: "dueña local",
        mes: null,
        anio: null,
        monto: null,
        estado: null,
        confianza: "media",
      },
    }),
    { keys, kinds: allowedKinds(true), query: "dueña local" },
  );
  assertEquals(result, null);
});

Deno.test("las palabras no traen signos ni más de seis", () => {
  const base = {
    clase: null,
    mes: null,
    anio: null,
    monto: null,
    estado: null,
    confianza: "alta",
  };
  const ok = parseInterpretOutput(
    JSON.stringify({ destino: null, busqueda: { ...base, palabras: 'cámara 29"; drop' } }),
    { keys, kinds: allowedKinds(true), query: "camara de 29" },
  );
  assertEquals(ok?.search?.text, "cámara 29 drop");
  const long = parseInterpretOutput(
    JSON.stringify({ destino: null, busqueda: { ...base, palabras: "a b c d e f g" } }),
    { keys, kinds: allowedKinds(true), query: "algo" },
  );
  assertEquals(long, null);
});

Deno.test("pregunta con el catálogo en caché y devuelve la lectura", async () => {
  let sent: Record<string, unknown> = {};
  const spent: number[] = [];
  const result = await runGlobalSearchInterpret(
    {
      createMessage: (params) => {
        sent = params;
        return Promise.resolve(answer({
          destino: { clave: "menu:/accounting/months", confianza: "alta" },
          busqueda: {
            clase: "expense",
            palabras: "",
            mes: 12,
            anio: null,
            monto: null,
            estado: null,
            confianza: "media",
          },
        }));
      },
      model: "claude-haiku-5-5",
      effort: "low",
      today: "2026-12-18",
      spent: (_usage, microusd) => void spent.push(microusd),
    },
    request("en qué se me fue la plata este mes"),
    true,
  );
  assertEquals(result.status, 200);
  assertEquals(result.body.interpretation, {
    destination: { key: "menu:/accounting/months", confidence: "alta" },
    search: { text: "gastos diciembre", kind: "expense", confidence: "media" },
  });
  const system = sent.system as Array<Record<string, unknown>>;
  assertEquals(system.length, 2);
  assertEquals(system[1].cache_control, { type: "ephemeral" });
  // La consulta va después del caché, con la fecha de hoy.
  const messages = sent.messages as Array<{ content: string }>;
  assertEquals(JSON.parse(messages[0].content), {
    hoy: "2026-12-18",
    consulta: "en qué se me fue la plata este mes",
  });
  // El registro lleva conteos y costo, nunca lo escrito.
  assert(!JSON.stringify(result.log).includes("plata"));
  assertEquals(typeof result.log.microusd, "number");
  // Y se anota, que antes sólo quedaba en ese registro (2026-12-30).
  assertEquals(spent, [result.log.microusd as number]);
});

Deno.test("un rechazo o una respuesta cortada no es una lectura", async () => {
  for (
    const [stop, failure] of [
      ["refusal", "rechazo"],
      ["max_tokens", "respuesta_cortada"],
      ["schema_enforcement_failed", "respuesta_invalida"],
    ]
  ) {
    const result = await runGlobalSearchInterpret(
      {
        createMessage: () => Promise.resolve(answer({}, stop)),
        model: "claude-haiku-5-5",
        effort: "low",
        today: "2026-12-18",
      },
      request(),
      true,
    );
    assertEquals(result.body, { ok: true, interpretation: null });
    assertEquals(result.log.state, failure);
    assertEquals(result.failure, failure);
  }
});

Deno.test("si Claude no contesta se dice por qué, para el registro del modelo", async () => {
  const result = await runGlobalSearchInterpret(
    {
      createMessage: () => Promise.reject(Object.assign(new Error("x"), { status: 404 })),
      model: "claude-haiku-5-5",
      effort: "low",
      today: "2026-12-18",
    },
    request(),
    true,
  );
  assertEquals(result.status, 502);
  assertEquals(result.body, { ok: false, error: "sin_respuesta" });
  assertEquals(result.failure, "modelo_no_disponible");
});

Deno.test("sin clave del modelo se dice, no se inventa", async () => {
  const result = await runGlobalSearchInterpret(
    { createMessage: null, model: "claude-haiku-5-5", effort: "low", today: "2026-12-18" },
    request(),
    true,
  );
  assertEquals(result.status, 503);
});

Deno.test("el catálogo dice qué clases ve esta persona", () => {
  const text = catalogText(request().destinations, allowedKinds(false));
  assert(text.includes("menu:/accounting/months · Resultado del mes · Contabilidad"));
  const kinds = text.split("\n")[1].split(", ");
  assert(kinds.includes("customer"));
  assert(!kinds.includes("expense"));
});

Deno.test("hoy es la fecha de Chile", () => {
  // 02:30 UTC del 19 es todavía el 18 en Santiago (UTC-3 en verano).
  assertEquals(chileToday(new Date("2026-12-19T02:30:00Z")), "2026-12-18");
});
