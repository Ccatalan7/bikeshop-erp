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
import { portraitStyles } from "./bike_portrait_styles.ts";

const ticket = { setId: "b1c10000-0000-4000-8000-000000000041", token: "a".repeat(64) };
const jpeg = new Uint8Array(20_000);
jpeg.set([0xff, 0xd8, 0xff]);
const lighter = jpeg.slice(0, 12_000);
const job = {
  attempt: 2,
  photo: "taller/bike-intake/juego/full.jpg",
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
    draw: () => Promise.resolve({ jpeg, usd: 0.05 }),
    lighten: () => Promise.resolve(lighter),
    ...over,
  };
  return { deps, calls, stored, weights, last: () => calls.at(-1)![1] };
}

Deno.test("con el boleto hace la imagen, la guarda y dice cuánto costó", async () => {
  const b = bench();
  assertEquals(await runBikePortrait(b.deps, ticket), { state: "done" });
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
    assertEquals(await runBikePortrait(b.deps, ticket), { state: "done" });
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
  const answer = await draw(jpeg, { brand: "Trek" });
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
  const answer = await draw(jpeg, {});
  assertEquals(answer, { error: "empty_answer", usd: 0.012 });
  const b = bench({ draw: () => Promise.resolve(answer) });
  await runBikePortrait(b.deps, ticket);
  assertEquals([b.last().p_error, b.last().p_usd], ["empty_answer", 0.012]);
});

Deno.test("sin conexión con el proveedor se intenta de nuevo", async () => {
  const draw = googlePortrait("x", (() => Promise.reject(new TypeError("red"))) as typeof fetch);
  assertEquals(await draw(jpeg, {}), { error: "provider_unreachable" });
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
