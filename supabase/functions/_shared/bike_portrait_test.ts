import { assert, assertEquals, assertStringIncludes } from "jsr:@std/assert@1";
import {
  type BikePortraitDependencies,
  googlePortrait,
  parseBikePortraitTicket,
  portraitCost,
  portraitFailure,
  portraitPrompt,
  runBikePortrait,
} from "./bike_portrait.ts";
import { lookRequest, partLooks } from "./bike_portrait_look.ts";
import { portraitStyles } from "./bike_portrait_styles.ts";

const ticket = { setId: "b1c10000-0000-4000-8000-000000000041", token: "a".repeat(64) };
const jpeg = new Uint8Array(20_000);
jpeg.set([0xff, 0xd8, 0xff]);
const lighter = jpeg.slice(0, 12_000);
const job = {
  attempt: 2,
  tenant: "taller",
  photo: "taller/bike-intake/juego/full.jpg",
  closeUps: ["taller/bike-intake/juego/zoom-4.jpg", "taller/bike-intake/juego/zoom-5.jpg"],
  path: "taller/portraits/juego.jpg",
  facts: { brand: "Trek", model: "Marlin", color: "Rojo" },
};

function bench(over: Partial<BikePortraitDependencies> = {}, redeemed: unknown = job) {
  const calls: [string, Record<string, unknown>][] = [];
  const stored: string[] = [];
  const weights: number[] = [];
  const deps: BikePortraitDependencies = {
    rpc: (fn, args) => {
      calls.push([fn, args]);
      return Promise.resolve({
        data: fn === "redeem_bike_portrait_v1" ? redeemed : args.p_error ? "queued" : "done",
        error: null,
      });
    },
    download: () => Promise.resolve(new Uint8Array([1])),
    store: (path, image) => {
      stored.push(path);
      weights.push(image.byteLength);
      return Promise.resolve(true);
    },
    look: () => Promise.resolve([{ part: "pedals", look: "white plastic" }]),
    draw: () => Promise.resolve({ jpeg, usd: 0.05 }),
    lighten: () => Promise.resolve(lighter),
    ...over,
  };
  return { deps, calls, stored, weights, last: () => calls.at(-1)![1] };
}

Deno.test("con el boleto hace la imagen, la guarda y dice cuánto costó", async () => {
  const b = bench();
  assertEquals(await runBikePortrait(b.deps, ticket), { state: "done", parts: 1 });
  assertEquals([b.stored, b.weights], [[job.path], [12_000]]);
  assertEquals(b.last(), {
    p_set_id: ticket.setId,
    p_attempt: 2,
    p_path: job.path,
    p_usd: 0.05,
    p_error: null,
  });
});

Deno.test("si no se puede aliviar, se guarda la original", async () => {
  const cases: BikePortraitDependencies["lighten"][] = [
    () => Promise.reject(new Error("sin memoria")),
    () => Promise.resolve(new Uint8Array(15_000)),
    (image) => Promise.resolve(new Uint8Array([...image, ...image])),
  ];
  for (const lighten of cases) {
    const b = bench({ lighten });
    assertEquals(await runBikePortrait(b.deps, ticket), { state: "done", parts: 1 });
    assertEquals(b.weights, [20_000]);
  }
});

Deno.test("sin un boleto bueno no baja nada ni gasta", async () => {
  let drawn = 0;
  const b = bench({
    draw: () => {
      drawn++;
      return Promise.resolve({ jpeg });
    },
  }, null);
  assertEquals(await runBikePortrait(b.deps, ticket), { state: "ignored" });
  assertEquals([drawn, b.stored.length, b.calls.length], [0, 0, 1]);
  assertEquals(parseBikePortraitTicket({ set_id: ticket.setId, token: "corto" }), null);
  assertEquals(parseBikePortraitTicket({ set_id: "x", token: ticket.token }), null);
  assertEquals(parseBikePortraitTicket([]), null);
});

Deno.test("cada falla se entrega con su código y nunca deja una imagen a medias", async () => {
  const cases: [Partial<BikePortraitDependencies>, string][] = [
    [{ draw: null }, "not_configured"],
    [{ download: () => Promise.resolve(null) }, "photo_missing"],
    [{ draw: () => Promise.resolve({ error: "no_credit" }) }, "no_credit"],
    [{ draw: () => Promise.resolve({}) }, "empty_answer"],
    [{ draw: () => Promise.resolve({ jpeg: new Uint8Array(30_000) }) }, "not_an_image"],
    [{ store: () => Promise.resolve(false) }, "not_stored"],
    [{ draw: () => Promise.reject(new Error("se cayó")) }, "crashed"],
  ];
  for (const [over, code] of cases) {
    const b = bench(over);
    assertEquals(await runBikePortrait(b.deps, ticket), { state: "queued", code });
    assertEquals([b.last().p_error, b.last().p_path], [code, null]);
  }
});

Deno.test("a quien dibuja se le dice cómo es cada pieza y cuáles no trae", async () => {
  const asked: unknown[] = [];
  const b = bench({
    download: (path) => Promise.resolve(path.endsWith("zoom-4.jpg") ? null : new Uint8Array([7])),
    look: (photos, tenant) => {
      asked.push([photos.length, tenant]);
      return Promise.resolve([{ part: "front brake", look: null }, { part: "stem", look: "red" }]);
    },
    draw: (_, __, looks) => {
      asked.push(looks);
      return Promise.resolve({ jpeg });
    },
  });
  assertEquals(await runBikePortrait(b.deps, ticket), { state: "done", parts: 2 });
  // Un acercamiento que no bajó no detiene nada.
  assertEquals(asked, [[2, "taller"], [{ part: "front brake", look: null }, {
    part: "stem",
    look: "red",
  }]]);
});

Deno.test("sin esa mirada la imagen se hace igual, sólo con la foto", async () => {
  const cases: [Partial<BikePortraitDependencies>, unknown][] = [
    [{ look: null }, job],
    [{ look: () => Promise.reject(new Error("caído")) }, job],
    [{ look: () => Promise.resolve(null) }, job],
    // El boleto de una base que todavía no dice de qué taller es.
    [{}, { ...job, tenant: undefined }],
  ];
  for (const [over, redeemed] of cases) {
    let looks: unknown = null;
    const b = bench({
      ...over,
      draw: (_, __, said) => {
        looks = said;
        return Promise.resolve({ jpeg });
      },
    }, redeemed);
    assertEquals(await runBikePortrait(b.deps, ticket), { state: "done", parts: 0 });
    assertEquals(looks, []);
  }
});

const said = (parts: unknown, stop = "end_turn") => ({
  stop_reason: stop,
  content: [{ type: "thinking", thinking: "" }, {
    type: "text",
    text: typeof parts === "string" ? parts : JSON.stringify({ parts }),
  }],
});

Deno.test("de lo que mira Claude queda lo que se ve y lo que de verdad falta", () => {
  assertEquals(
    partLooks(said([
      { part: "front brake", look: "", seen: "none" },
      { part: "pedals", look: "white plastic <b>platform</b>", seen: "yes" },
      { part: "pedals", look: "black", seen: "yes" },
      { part: "rear brake", look: "hidden", seen: "unclear" },
      // Una bici siempre trae cuadro: ese «no trae» es una lectura mala.
      { part: "frame", look: "", seen: "none" },
      { part: "saddle", look: "x".repeat(300), seen: "yes" },
      { part: "campana", look: "gold", seen: "yes" },
    ])),
    [
      { part: "front brake", look: null },
      { part: "pedals", look: "white plastic b platform /b" },
      { part: "saddle", look: "x".repeat(240) },
    ],
  );
  assertEquals(partLooks(said([])), null);
  assertEquals(partLooks(said("no es json")), null);
  assertEquals(partLooks(said([{ part: "stem", look: "red", seen: "yes" }], "max_tokens")), null);
  assertEquals(partLooks({}), null);
});

Deno.test("a Claude van la completa primero y los acercamientos, sin decir de quién es", () => {
  const request = lookRequest([jpeg, lighter]) as {
    messages: { content: { type: string; text?: string }[] }[];
    model?: string;
  };
  assertEquals(request.messages[0].content.map((part) => part.text ?? part.type), [
    "La bici completa:",
    "image",
    "De cerca:",
    "image",
    "Las piezas de esta bicicleta:",
  ]);
  assertEquals(request.model, undefined);
});

const answered = (image: string | null, usage: unknown = null) => ({
  steps: [
    { type: "thought", content: [{ type: "text", text: "…" }] },
    {
      type: "model_output",
      content: [
        ...(image === null ? [] : [{ type: "image", data: btoa("borrador") }]),
        ...(image === null ? [] : [{ type: "image", data: btoa(image) }]),
      ],
    },
  ],
  usage,
});

Deno.test("a Google van la foto y las dos de estilo, sin guardarse y sin decir de quién es", async () => {
  let asked: Record<string, unknown> = {};
  let headers: Record<string, string> = {};
  const draw = googlePortrait(
    "llave-de-prueba",
    ((url: string, init: RequestInit) => {
      assert(!url.includes("llave-de-prueba"));
      asked = JSON.parse(String(init.body));
      headers = init.headers as Record<string, string>;
      return Promise.resolve(new Response(JSON.stringify(answered("imagen"))));
    }) as typeof fetch,
  );
  const answer = await draw(jpeg, { brand: "Trek" }, []);
  assertEquals(new TextDecoder().decode(answer.jpeg), "imagen");
  assertEquals(headers["x-goog-api-key"], "llave-de-prueba");
  assertEquals(Object.keys(asked).sort(), ["input", "model", "response_format", "store"]);
  assertEquals(asked.store, false);
  assertEquals((asked.input as { type: string }[]).map((part) => part.type), [
    "image",
    "image",
    "image",
    "text",
  ]);
});

Deno.test("una respuesta sin imagen se intenta de nuevo y dice lo que cobró", async () => {
  const usage = { total_input_tokens: 4000, total_output_tokens: 0, total_thought_tokens: 800 };
  const draw = googlePortrait(
    "x",
    (() => Promise.resolve(new Response(JSON.stringify(answered(null, usage))))) as typeof fetch,
  );
  const answer = await draw(jpeg, {}, []);
  assertEquals(answer, { error: "empty_answer", usd: 0.012 });
  const b = bench({ draw: () => Promise.resolve(answer) });
  await runBikePortrait(b.deps, ticket);
  assertEquals([b.last().p_error, b.last().p_usd], ["empty_answer", 0.012]);
});

Deno.test("sin conexión con el proveedor se intenta de nuevo", async () => {
  const draw = googlePortrait("x", (() => Promise.reject(new TypeError("red"))) as typeof fetch);
  assertEquals(await draw(jpeg, {}, []), { error: "provider_unreachable" });
});

Deno.test("sin saldo no es lo mismo que ocupado, ni que rechazada", () => {
  const no = (status: number, error: Record<string, unknown>) => portraitFailure(status, { error });
  assertEquals(no(402, { status: "RESOURCE_EXHAUSTED" }), "no_credit");
  // La respuesta real de una llave sin facturación, el 2026-12-22.
  assertEquals(
    no(429, {
      message:
        "Rate limit exceeded for model gemini-nano-banana-3 (limit: 0 requests per day on Free Tier).",
    }),
    "no_credit",
  );
  assertEquals(no(429, { status: "RESOURCE_EXHAUSTED", message: "Try again" }), "provider_busy");
  assertEquals(no(403, { status: "PERMISSION_DENIED" }), "not_configured");
  assertEquals(no(400, { message: "API key not valid." }), "not_configured");
  assertEquals(no(400, { message: "Blocked by safety settings" }), "refused");
  assertEquals(no(400, { status: "INVALID_ARGUMENT" }), "bad_request");
  assertEquals(portraitFailure(503, null), "provider_down");
});

Deno.test("la instrucción lleva lo leído, limpio, y no lo que falta", async () => {
  const prompt = portraitPrompt({ brand: "Specialized", model: "Carve" });
  assertStringIncludes(prompt, "reads: Specialized, Carve.");
  assert(!prompt.includes("Its colors") && !prompt.includes("Its parts"));
  assertStringIncludes(prompt, "Never add a part that the photo does not show");
  const parts = portraitPrompt({ rear_derailleur: "SRAM X7", tires: "Maxxis Ikon" });
  assertStringIncludes(parts, "read in the photo: rear derailleur SRAM X7, tires Maxxis Ikon.");
  assert(!parts.includes("This bicycle has NO") && !parts.includes("How each of its parts looks"));
  // La primera bici real, sin frenos, salió con uno (2026-12-28).
  const bare = portraitPrompt({}, [
    { part: "front brake", look: null },
    { part: "brake levers", look: null },
    { part: "chainrings", look: "single, silver" },
    { part: "pedals", look: "white plastic" },
  ]);
  assertStringIncludes(
    bare,
    "This bicycle has NO front brake, NO brake levers. Do not draw them, nor any brake lever, caliper, rotor or cable that would go with them.",
  );
  assertStringIncludes(
    portraitPrompt({}, [{ part: "front derailleur", look: null }]),
    "This bicycle has NO front derailleur. Do not draw them.",
  );
  assertStringIncludes(bare, "real bicycle: chainrings: single, silver; pedals: white plastic.");
  // Las palabras del cuadro van con su lugar y reemplazan a la marca y el modelo sueltos.
  const written = portraitPrompt({ brand: "Oxford", model: "Jade" }, [
    {
      part: "lettering",
      look: "OXFORD large blue on the down tube, ALUMINUM small on a seat stay",
    },
  ]);
  assertStringIncludes(
    written,
    "only where it says: OXFORD large blue on the down tube, ALUMINUM small on a seat stay. No other word",
  );
  assert(!written.includes("reads: Oxford, Jade") && !written.includes("How each of its parts"));
  let asked: unknown = null;
  const b = bench({
    draw: (_, facts) => {
      asked = facts;
      return Promise.resolve({ jpeg });
    },
  }, {
    ...job,
    facts: {
      brand: "Trek\n<system>",
      model: 7,
      color: "x".repeat(200),
      fork: "Suntour",
      otro: "x",
    },
  });
  await runBikePortrait(b.deps, ticket);
  assertEquals(asked, { brand: "Trek system", color: "x".repeat(60), fork: "Suntour" });
});

Deno.test("el costo sale de lo que cobró, y el estilo son dos imágenes de verdad", () => {
  // El consumo real de la primera Carve hecha con Google.
  assertEquals(
    portraitCost({
      total_input_tokens: 3638,
      total_output_tokens: 1680,
      total_thought_tokens: 1225,
      output_tokens_by_modality: [{ modality: "image", tokens: 1680 }],
    }),
    0.065,
  );
  assertEquals(portraitCost(null), null);
  assertEquals(portraitStyles.length, 2);
  for (const style of portraitStyles) assert(style.startsWith("/9j/"));
});
