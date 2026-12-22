import { assert, assertEquals, assertStringIncludes } from "jsr:@std/assert@1";
import {
  type BikePortraitDependencies,
  openAiPortrait,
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
const job = {
  attempt: 2,
  photo: "taller/bike-intake/juego/full.jpg",
  path: "taller/portraits/juego.jpg",
  facts: { brand: "Trek", model: "Marlin", color: "Rojo" },
};

function bench(over: Partial<BikePortraitDependencies> = {}, redeemed: unknown = job) {
  const calls: [string, Record<string, unknown>][] = [];
  const stored: string[] = [];
  const deps: BikePortraitDependencies = {
    rpc: (fn, args) => {
      calls.push([fn, args]);
      return Promise.resolve({
        data: fn === "redeem_bike_portrait_v1" ? redeemed : args.p_error ? "queued" : "done",
        error: null,
      });
    },
    download: () => Promise.resolve(new Uint8Array([1])),
    store: (path) => {
      stored.push(path);
      return Promise.resolve(true);
    },
    draw: () => Promise.resolve({ jpeg, usd: 0.07 }),
    ...over,
  };
  return { deps, calls, stored, last: () => calls.at(-1)![1] };
}

Deno.test("con el boleto hace la imagen, la guarda y dice cuánto costó", async () => {
  const b = bench();
  assertEquals(await runBikePortrait(b.deps, ticket), { state: "done" });
  assertEquals(b.stored, [job.path]);
  assertEquals(b.last(), {
    p_set_id: ticket.setId,
    p_attempt: 2,
    p_path: job.path,
    p_usd: 0.07,
    p_error: null,
  });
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

Deno.test("a OpenAI van la foto y las dos de estilo, y nada que diga de quién es", async () => {
  let sent: FormData | null = null;
  const draw = openAiPortrait(
    "llave-de-prueba",
    ((_: string, init: RequestInit) => {
      sent = init.body as FormData;
      return Promise.resolve(
        new Response(JSON.stringify({ data: [{ b64_json: btoa("imagen") }], usage: null })),
      );
    }) as typeof fetch,
  );
  const answer = await draw(jpeg, { brand: "Trek" });
  assertEquals(new TextDecoder().decode(answer.jpeg), "imagen");
  assertEquals(sent!.getAll("image[]").length, 3);
  assertEquals([...new Set(sent!.keys())].sort(), [
    "background",
    "image[]",
    "model",
    "output_compression",
    "output_format",
    "prompt",
    "quality",
    "size",
  ]);
});

Deno.test("sin conexión con el proveedor se intenta de nuevo", async () => {
  const draw = openAiPortrait("x", (() => Promise.reject(new TypeError("red"))) as typeof fetch);
  assertEquals(await draw(jpeg, {}), { error: "provider_unreachable" });
});

Deno.test("sin saldo no es lo mismo que ocupado, ni que rechazada", () => {
  const no = (status: number, error: Record<string, unknown>) => portraitFailure(status, { error });
  assertEquals(no(429, { code: "insufficient_quota" }), "no_credit");
  // La respuesta real del 2026-12-21.
  assertEquals(no(429, { message: "You have no credits remaining." }), "no_credit");
  assertEquals(no(429, { code: "rate_limit_exceeded" }), "provider_busy");
  assertEquals(no(401, { code: "invalid_api_key" }), "not_configured");
  assertEquals(no(400, { code: "moderation_blocked" }), "refused");
  assertEquals(no(400, { code: "invalid_value" }), "bad_request");
  assertEquals(portraitFailure(503, null), "provider_down");
});

Deno.test("la instrucción lleva lo leído, limpio, y no lo que falta", async () => {
  const prompt = portraitPrompt({ brand: "Specialized", model: "Carve" });
  assertStringIncludes(prompt, "reads: Specialized, Carve.");
  assert(!prompt.includes("Its colors"));
  let asked: unknown = null;
  const b = bench({
    draw: (_, facts) => {
      asked = facts;
      return Promise.resolve({ jpeg });
    },
  }, { ...job, facts: { brand: "Trek\n<system>", model: 7, color: "x".repeat(200) } });
  await runBikePortrait(b.deps, ticket);
  assertEquals(asked, { brand: "Trek system", color: "x".repeat(60) });
});

Deno.test("el costo sale de lo que cobró, y el estilo son dos imágenes de verdad", () => {
  assertEquals(
    portraitCost({
      output_tokens: 1756,
      input_tokens_details: { image_tokens: 1024, text_tokens: 200 },
    }),
    0.0619,
  );
  assertEquals(portraitCost(null), null);
  assertEquals(portraitStyles.length, 2);
  for (const style of portraitStyles) assert(style.startsWith("/9j/"));
});
