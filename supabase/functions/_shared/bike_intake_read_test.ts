import { assert, assertEquals } from "https://deno.land/std@0.224.0/assert/mod.ts";
import {
  type BikePhoto,
  bikePhotoFields,
  type BikePhotoReading,
  cleanValue,
  completeWithSheet,
  lookupRequest,
  onlySeen,
  parseBikeIntakeRequest,
  readBikePhotos,
  seeRequest,
  storedReading,
} from "./bike_intake_read.ts";

type Json = Record<string, unknown>;

const SET = "0b7c1d7e-0000-4000-8000-000000000001";
const jpeg = (last: number) => new Uint8Array([0xff, 0xd8, 0xff, last]);
const photos: BikePhoto[] = [
  { name: "full", bytes: jpeg(1) },
  { name: "drivetrain", bytes: jpeg(2) },
  { name: "zoom-1", bytes: jpeg(3) },
];
const says = (answer: unknown, stop = "end_turn", extra: unknown[] = []): Json => ({
  stop_reason: stop,
  content: [...extra, { type: "text", text: JSON.stringify(answer) }],
});
const row = (field: string, value: string, more: Json = {}) => ({
  field,
  value,
  evidence: "se lee en el cuadro",
  confidence: "high",
  ...more,
});
const seen = (facts: BikePhotoReading["facts"]): BikePhotoReading => ({
  clear: true,
  facts,
  source: null,
});
const photoFact = (value: string, confidence: "high" | "low" = "high") => ({
  value,
  confidence,
  from: "foto" as const,
  evidence: "en el cuadro",
});

Deno.test("el pedido de la app: un juego, un paso y sólo los campos de la ficha", () => {
  const asked = parseBikeIntakeRequest({
    setId: SET.toUpperCase(),
    stage: "see",
    facts: { brand: "  Trek\n", customer: "Privado", model: "", color: 7 },
  });
  assertEquals(asked, { setId: SET, stage: "see", facts: { brand: "Trek" } });
  assertEquals(parseBikeIntakeRequest({ setId: "../otro", stage: "see" }), null);
  assertEquals(parseBikeIntakeRequest({ setId: SET, stage: "delete" }), null);
  assertEquals(parseBikeIntakeRequest([]), null);
});

Deno.test("ver manda todas las fotos con su nombre y no busca en internet", () => {
  const request = seeRequest(photos, { brand: "Trek" });
  const [message] = request.messages as { content: Json[] }[];
  assertEquals(message.content.filter((block) => block.type === "image").length, 3);
  assertEquals((message.content[0] as Json).text, "La bici completa:");
  assert(JSON.stringify(message.content.at(-1)).includes("Trek"));
  assertEquals(request.tools, undefined);
  assertEquals(request.model, undefined);
});

Deno.test("lo que se ve: cada dato con su certeza y sólo si está bien escrito", async () => {
  const { reading, failure } = await readBikePhotos({
    ask: () =>
      Promise.resolve(says({
        clear: true,
        facts: [
          row("brand", "Specialized"),
          row("model", "Carve", { confidence: "low" }),
          row("type", "mountain_hardtail"),
          row("type", "road"),
          row("brakes", "disco hidráulico"),
          row("wheel", "29 pulgadas"),
          row("years", "2013"),
          row("color", "Rojo y negro", { evidence: "" }),
          row("frame_number", "WSBC123"),
        ],
      })),
  }, { stage: "see", photos, facts: {}, seen: null });
  assertEquals(failure, null);
  assertEquals(reading?.source, null);
  assertEquals(Object.keys(reading!.facts), ["brand", "model", "type", "wheel", "years", "color"]);
  assertEquals(reading!.facts.type?.value, "mountain_hardtail");
  assertEquals(reading!.facts.wheel?.value, '29"');
  assertEquals(reading!.facts.model?.confidence, "low");
  // Una certeza alta sin decir qué se vio no es alta.
  assertEquals(reading!.facts.color?.confidence, "low");
  assert(Object.values(reading!.facts).every((fact) => fact.from === "foto"));
});

Deno.test("los piñones son los que dice el mando, no los que alguien cuenta", async () => {
  const speeds = async (counted: string | null, numbers: string, end: boolean) => {
    const { reading } = await readBikePhotos({
      ask: () =>
        Promise.resolve(says({
          clear: true,
          shifter_numbers: numbers,
          shifter_end: end,
          facts: counted ? [row("speeds", counted, { confidence: "low" })] : [],
        })),
    }, { stage: "see", photos, facts: {}, seen: null });
    const fact = reading?.facts.speeds;
    return fact ? [fact.value, fact.confidence] : null;
  };
  // Con la palanca encima del último número, el 7 que falta no se inventa.
  assertEquals(await speeds("7", "1 2 3 4 5 6", false), ["6", "low"]);
  assertEquals(await speeds("3x7", "1 2 3 4 5 6", true), ["3x6", "high"]);
  assertEquals(await speeds(null, "1-2-3-4-5-6-7-8", true), ["8", "high"]);
  // El mando de los platos, o una ventanilla cortada: no dice cuántos piñones son.
  assertEquals(await speeds("3x7", "1 2 3", true), ["3x7", "low"]);
  assertEquals(await speeds("9", "", false), ["9", "low"]);
  assertEquals(await speeds(null, "1 2 3", false), null);
  assertEquals(await speeds(null, "1 2 3 4 5", false), null);
  assertEquals(await speeds(null, "1 2 3 4 5", true), ["5", "high"]);
});

Deno.test("la ficha de fábrica no cambia los piñones del mando: sólo pone los platos", () => {
  const onShifter = {
    value: "6",
    confidence: "high" as const,
    from: "foto" as const,
    evidence: "El mando derecho marca hasta el 6",
  };
  const sheet = (value: string) => ({
    facts: {
      speeds: { value, confidence: "low" as const, from: "ficha" as const, evidence: "«7-speed»" },
    },
    source: "https://fabrica.example/modelo",
  });
  const with3 = completeWithSheet(seen({ speeds: onShifter }), sheet("3x7")).facts.speeds;
  assertEquals([with3?.value, with3?.confidence, with3?.from], ["3x6", "low", "foto"]);
  const whole = completeWithSheet(
    seen({ speeds: { ...onShifter, value: "2x6" } }),
    sheet("3x7"),
  ).facts.speeds;
  assertEquals([whole?.value, whole?.confidence], ["2x6", "high"]);
  // Contados a ojo valen menos que la ficha.
  const counted = completeWithSheet(seen({ speeds: photoFact("7", "low") }), sheet("3x8"));
  assertEquals(counted.facts.speeds?.value, "3x8");
});

Deno.test("una foto que no sirve no llena nada, aunque traiga datos", async () => {
  const { reading } = await readBikePhotos({
    ask: () => Promise.resolve(says({ clear: false, facts: [row("brand", "Inventada")] })),
  }, { stage: "see", photos, facts: {}, seen: null });
  assertEquals(reading, { clear: false, facts: {}, source: null });
});

Deno.test("una respuesta cortada, rechazada o ilegible se dice con su código", async () => {
  const outcome = async (message: Json) =>
    (await readBikePhotos({ ask: () => Promise.resolve(message) }, {
      stage: "see",
      photos,
      facts: {},
      seen: null,
    })).failure;
  assertEquals(await outcome(says({ clear: true }, "max_tokens")), "respuesta_cortada");
  assertEquals(await outcome(says({}, "schema_enforcement_failed")), "respuesta_invalida");
  assertEquals(await outcome(says({}, "refusal")), "rechazo");
  assertEquals(await outcome({ stop_reason: "end_turn", content: [] }), "respuesta_invalida");
  assertEquals(await outcome(says({ clear: true, facts: "no" })), "respuesta_invalida");
});

Deno.test("buscar la ficha manda sólo la foto completa y lo ya leído", () => {
  const request = lookupRequest(
    photos,
    seen({ brand: photoFact("Specialized"), model: photoFact("Carve", "low") }),
    { color: "Rojo" },
  );
  const [message] = request.messages as { content: Json[] }[];
  assertEquals(message.content.filter((block) => block.type === "image").length, 1);
  const text = String(message.content.at(-1)?.text);
  assert(text.includes("Specialized") && text.includes("Carve (probable)"));
  assert(text.includes("Rojo"));
  assertEquals((request.tools as Json[]).map((tool) => tool.name), ["web_search", "web_fetch"]);
  // Sin la marca, cada paso de la búsqueda vuelve a cobrar todo lo anterior.
  assertEquals(message.content.at(-1)?.cache_control, { type: "ephemeral" });
});

Deno.test("la ficha completa lo que falta, siempre por confirmar, y la foto manda", async () => {
  const { reading, page } = await readBikePhotos({
    ask: () =>
      Promise.resolve(says(
        {
          found: true,
          source: "https://www.example.com/carve-comp-29",
          name: "Carve Comp 29",
          exact: true,
          facts: [
            row("brand", "Specialized", { on_the_sheet: true, on_this_bike: true }),
            row("model", "Carve Comp 29", { on_the_sheet: true, on_this_bike: true }),
            row("years", "2013", { on_the_sheet: true, on_this_bike: true }),
            row("rear_derailleur", "SRAM X5", { on_the_sheet: true, on_this_bike: false }),
            row("fork", "RockShox Recon Gold TK", { on_the_sheet: true, on_this_bike: true }),
            row("crankset", "SRAM S1250", { on_the_sheet: true, on_this_bike: true }),
            row("cassette", "Shimano HG50 11-34", { on_the_sheet: true, on_this_bike: true }),
            row("color", "Rojo, negro y blanco", { on_the_sheet: true, on_this_bike: true }),
            row("fork_travel_mm", "100 mm", { on_the_sheet: true, on_this_bike: true }),
            row("tires", "De memoria", { on_the_sheet: false, on_this_bike: true }),
          ],
        },
        "end_turn",
        // Lo que escribe entre una búsqueda y otra no es la respuesta.
        [{ type: "text", text: "Voy a buscar la ficha." }],
      )),
  }, {
    stage: "lookup",
    photos,
    facts: {},
    seen: seen({
      brand: photoFact("Specialized"),
      model: photoFact("Carve"),
      rear_derailleur: photoFact("SRAM X7"),
      fork: photoFact("RockShox"),
      crankset: photoFact("Truvativ", "low"),
      cassette: photoFact("SRAM"),
      color: photoFact("Rojo y negro"),
    }),
  });
  const facts = reading!.facts;
  assertEquals(reading!.source, "https://www.example.com/carve-comp-29");
  assertEquals([facts.brand?.from, facts.brand?.confidence], ["foto", "high"]);
  // «Carve» y «RockShox» se leen en la bici; el nombre completo lo dice la ficha.
  assertEquals([facts.model?.value, facts.model?.from], ["Carve Comp 29", "ficha"]);
  assertEquals([facts.fork?.value, facts.fork?.confidence], ["RockShox Recon Gold TK", "low"]);
  assertEquals(facts.crankset?.value, "SRAM S1250");
  // Lo que se leyó y no calza con la ficha es una pieza cambiada.
  assertEquals([facts.rear_derailleur?.value, facts.cassette?.value], ["SRAM X7", "SRAM"]);
  assertEquals([facts.color?.value, facts.color?.from], ["Rojo y negro", "foto"]);
  assertEquals([facts.fork_travel_mm?.value, facts.years?.confidence], ["100", "low"]);
  assertEquals(facts.tires, undefined);
  // Al catálogo va la ficha entera, con el cambio de fábrica que esta bici ya no tiene.
  assertEquals([page?.name, page?.exact, page?.source], [
    "Carve Comp 29",
    true,
    "https://www.example.com/carve-comp-29",
  ]);
  assertEquals(page?.facts.rear_derailleur?.value, "SRAM X5");
  assertEquals(page?.facts.brand?.value, "Specialized");
  assertEquals(page?.facts.tires, undefined);
});

Deno.test("una versión en duda se aprende entera, y a la bici no llega su año", async () => {
  const sheet = (change: Json = {}) => ({
    found: true,
    source: "https://www.example.com/marlin-5-2026",
    name: "Marlin 5 Gen 3",
    exact: false,
    facts: [
      row("brand", "Trek", { on_the_sheet: true, on_this_bike: true }),
      row("model", "Marlin 5", { on_the_sheet: true, on_this_bike: true }),
      row("years", "2026", { on_the_sheet: true, on_this_bike: false }),
      row("speeds", "2x9", { on_the_sheet: true, on_this_bike: false }),
      row("brakes", "hydraulic_disc", { on_the_sheet: true, on_this_bike: true }),
    ],
    ...change,
  });
  const look = async (answer: Json) =>
    await readBikePhotos({ ask: () => Promise.resolve(says(answer)) }, {
      stage: "lookup",
      photos,
      facts: {},
      seen: seen({ brand: photoFact("Trek"), model: photoFact("Marlin 5") }),
    });
  const { reading, page } = await look(sheet());
  assertEquals([reading?.facts.model?.value, reading?.facts.model?.from], ["Marlin 5", "foto"]);
  assertEquals([reading?.facts.years, reading?.facts.speeds], [undefined, undefined]);
  assertEquals(reading?.facts.brakes?.value, "hydraulic_disc");
  assertEquals([page?.exact, page?.facts.years?.value, page?.facts.speeds?.value], [
    false,
    "2026",
    "2x9",
  ]);
  // Sin nombre o sin año no se sabe de qué modelo es: no se guarda.
  assertEquals((await look(sheet({ name: " " }))).page, null);
  const noYear = sheet().facts.filter((fact) => fact.field !== "years");
  assertEquals((await look(sheet({ facts: noYear }))).page, null);
});

Deno.test("sin una ficha con enlace queda lo que se vio", async () => {
  for (
    const answer of [
      { found: false, source: "", facts: [] },
      {
        found: true,
        source: "de memoria",
        name: "Marlin 5",
        exact: true,
        facts: [row("years", "2013", { on_the_sheet: true, on_this_bike: true })],
      },
      { found: true, source: "javascript:alert(1)", facts: [] },
    ]
  ) {
    const { reading, page } = await readBikePhotos({ ask: () => Promise.resolve(says(answer)) }, {
      stage: "lookup",
      photos,
      facts: {},
      seen: seen({ brand: photoFact("Trek") }),
    });
    assertEquals([reading, page], [seen({ brand: photoFact("Trek") }), null]);
  }
});

Deno.test("una búsqueda larga se manda a seguir con lo mismo y no da vueltas sin fin", async () => {
  const asked: Json[] = [];
  const paused = {
    stop_reason: "pause_turn",
    content: [{ type: "server_tool_use", id: "s1", name: "web_search", input: {} }],
  };
  const run = (answers: Json[]) =>
    readBikePhotos({
      ask: (request) => {
        asked.push(request);
        return Promise.resolve(answers.shift() ?? paused);
      },
    }, { stage: "lookup", photos, facts: {}, seen: seen({}) });
  const done = await run([
    paused,
    says({
      found: true,
      source: "https://example.com/f",
      facts: [row("years", "2013", { on_the_sheet: true, on_this_bike: true })],
    }),
  ]);
  assertEquals(done.reading?.facts.years?.value, "2013");
  const second = asked[1].messages as { role: string; content: unknown[] }[];
  assertEquals(second.map((message) => message.role), ["user", "assistant"]);
  assertEquals(second[1].content, paused.content);
  asked.length = 0;
  assertEquals((await run([])).failure, "respuesta_cortada");
  assertEquals(asked.length, 4);
});

Deno.test("cada campo en la forma que guarda la ficha de la bici", () => {
  const cases: [Parameters<typeof cleanValue>[0], string, string | null][] = [
    ["wheel", "700", "700c"],
    ["wheel", "27,5", '27.5"'],
    ["wheel", "aro 29", '29"'],
    ["wheel", "29x2.1", null],
    ["years", "2013 - 2014", "2013-2014"],
    ["years", "2014-2013", null],
    ["years", "MY13", null],
    ["fork_travel_mm", "100mm", "100"],
    ["fork_travel_mm", "4 pulgadas", null],
    ["seatpost_diameter_mm", "27,2", "27.2"],
    ["seatpost_diameter_mm", "300", null],
    ["speeds", "2 x 10", "2x10"],
    ["speeds", "10", "10"],
    ["speeds", "27", null],
    ["chainrings", "22/36 dientes", "36/22"],
    ["chainrings", "doble", null],
    ["type", "MTB", null],
    ["brakes", "hydraulic_disc", "hydraulic_disc"],
    ["color", " Rojo\u0000 y  negro ", "Rojo y negro"],
    ["color", "negro mate / AZUL MARINO", "Negro y azul marino"],
    ["color", "Rojo, negro, blanco, gris y verde", "Rojo, negro, blanco y gris"],
    ["color", "tornasol", null],
  ];
  for (const [field, raw, expected] of cases) {
    assertEquals(cleanValue(field, raw), expected, `${field}: ${raw}`);
  }
  assertEquals(cleanValue("fork", "a".repeat(400))?.length, 100);
  assertEquals(cleanValue("fork", 7), null);
});

Deno.test("lo guardado se vuelve a leer, y buscar de nuevo parte de lo visto", () => {
  const reading = completeWithSheet(
    seen({ brand: photoFact("Trek"), wheel: photoFact('29"') }),
    {
      source: "https://example.com/f",
      facts: { years: { value: "2020", confidence: "low", from: "ficha", evidence: null } },
    },
  );
  const stored = storedReading(JSON.parse(JSON.stringify(reading)));
  assertEquals(stored, reading);
  const modelSheet = {
    id: "0b7c1d7e-0000-4000-8000-000000000009",
    brand: "Trek",
    name: "Marlin 5 Gen 3",
    year: 2026,
    exact: true,
  };
  assertEquals(storedReading({ ...reading, modelSheet })?.modelSheet, modelSheet);
  assertEquals(storedReading({ ...reading, modelSheet: { ...modelSheet, id: "x" } }), reading);
  assertEquals(Object.keys(onlySeen(stored)!.facts), ["brand", "wheel"]);
  assertEquals(storedReading({ clear: "sí" }), null);
  assertEquals(storedReading(null), null);
});

Deno.test("los campos son los del contrato con la app", () => {
  assertEquals(bikePhotoFields.length, 21);
  assertEquals(new Set(bikePhotoFields).size, 21);
});
