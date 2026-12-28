import { assert, assertEquals } from "https://deno.land/std@0.224.0/assert/mod.ts";
import { type BikePhotoSet, handleBikeIntake, type IntakePorts } from "./handler.ts";

type Json = Record<string, unknown>;

const SET = "0b7c1d7e-0000-4000-8000-000000000001";
const TENANT = "0b7c1d7e-0000-4000-8000-00000000000a";
const jpeg = new Uint8Array([0xff, 0xd8, 0xff, 0x01]);
const answer = (clear = true): Json => ({
  stop_reason: "end_turn",
  content: [{
    type: "text",
    text: JSON.stringify({
      clear,
      facts: [{ field: "brand", value: "Trek", evidence: "en el cuadro", confidence: "high" }],
    }),
  }],
});

function world(
  change: Partial<IntakePorts> & { set?: Partial<BikePhotoSet> | null; searches?: boolean } = {},
) {
  const seen = {
    begun: [] as string[],
    finished: [] as { stage: string; reading: unknown; error: string | null }[],
    paths: [] as string[],
    asked: 0,
    notes: [] as unknown[],
    sessions: [] as string[],
  };
  const { set, searches: _, ...ports } = change;
  const made: IntakePorts = {
    photoSet: () =>
      Promise.resolve(
        set === null ? null : {
          id: SET,
          tenantId: TENANT,
          files: ["full", "zoom-1"],
          reading: null,
          readingStatus: "pending",
          ...set,
        },
      ),
    // La ficha se busca aparte, en su prueba.
    begin: (_, stage) => {
      seen.begun.push(stage);
      return Promise.resolve(stage === "lookup" && !change.searches ? "too_many_readings" : null);
    },
    finish: (_, stage, result) => {
      seen.finished.push({ stage, reading: result.reading, error: result.error });
      return Promise.resolve(null);
    },
    download: (path) => {
      seen.paths.push(path);
      return Promise.resolve(jpeg);
    },
    ask: () => {
      seen.asked++;
      return Promise.resolve(answer());
    },
    note: (outcome) => seen.notes.push(outcome),
    background: () => {},
    ...ports,
  };
  const call = (
    body: unknown = { setId: SET, stage: "see", facts: {} },
    init: RequestInit = {},
    by?: number,
  ) =>
    handleBikeIntake(
      new Request("http://localhost/", {
        method: "POST",
        headers: { authorization: "Bearer sesion" },
        body: JSON.stringify(body),
        ...init,
      }),
      (authorization) => {
        seen.sessions.push(authorization);
        return made;
      },
      by,
    );
  return { seen, call };
}

Deno.test("ver: baja las fotos de esa carpeta, contesta y guarda lo mismo", async () => {
  const { seen, call } = world();
  const response = await call();
  assertEquals(response.status, 200);
  const body = await response.json();
  assertEquals(body, {
    clear: true,
    facts: { brand: { value: "Trek", confidence: "high", from: "foto", evidence: "en el cuadro" } },
    source: null,
  });
  assertEquals(seen.sessions, ["Bearer sesion"]);
  assertEquals(seen.paths, [
    `${TENANT}/bike-intake/${SET}/full.jpg`,
    `${TENANT}/bike-intake/${SET}/zoom-1.jpg`,
  ]);
  assertEquals(seen.finished, [{ stage: "see", reading: body, error: null }]);
  // El registro lleva códigos y cuentas, nunca lo leído.
  assert(!JSON.stringify(seen.notes).includes("Trek"));
});

Deno.test("sin sesión, sin juego de su taller o con un pedido malo no se lee nada", async () => {
  const mine = world();
  assertEquals((await mine.call({}, { headers: {} })).status, 401);
  assertEquals((await mine.call({ setId: SET, stage: "borrar" })).status, 400);
  assertEquals(
    (await mine.call({ setId: SET, stage: "see", facts: { brand: "x".repeat(9000) } })).status,
    400,
  );
  assertEquals((await mine.call(undefined, { method: "GET", body: undefined })).status, 405);
  const other = world({ set: null });
  assertEquals((await other.call()).status, 404);
  assertEquals(mine.seen.asked + other.seen.asked, 0);
  assertEquals(other.seen.paths, []);
});

Deno.test("lo que ya se leyó se contesta sin gastar de nuevo", async () => {
  const reading = {
    clear: true,
    facts: { brand: { value: "Trek", confidence: "high", from: "foto", evidence: null } },
    source: null,
  };
  const { seen, call } = world({ set: { reading, readingStatus: "seen" }, searches: true });
  assertEquals(await (await call()).json(), reading);
  assertEquals([seen.asked, seen.begun.length], [0, 0]);
  // Buscar la ficha sí es otro paso.
  await call({ setId: SET, stage: "lookup", facts: {} });
  assertEquals(seen.begun, ["lookup"]);
});

Deno.test("una búsqueda que falló se repite, y lo que se vio sigue sirviendo", async () => {
  const reading = {
    clear: true,
    facts: { brand: { value: "Trek", confidence: "high", from: "foto", evidence: null } },
    source: null,
  };
  const failed = world({ set: { reading, readingStatus: "failed" }, searches: true });
  assertEquals(await (await failed.call()).json(), reading);
  assertEquals(failed.seen.asked, 0);
  await failed.call({ setId: SET, stage: "lookup", facts: {} });
  assertEquals(failed.seen.asked, 1);
  // Con otra foto en el juego, lo anterior ya no vale.
  const more = world({ set: { reading, readingStatus: "pending" } });
  await more.call();
  assertEquals(more.seen.begun, ["see", "lookup"]);
});

Deno.test("una foto que no se entendió no se busca en internet", async () => {
  const { seen, call } = world({
    set: { reading: { clear: false, facts: {}, source: null }, readingStatus: "done" },
  });
  const response = await call({ setId: SET, stage: "lookup", facts: {} });
  assertEquals(await response.json(), { clear: false, facts: {}, source: null });
  assertEquals(seen.asked, 0);
});

Deno.test("apagado, sin llave o con demasiadas lecturas se dice cuál fue", async () => {
  const refused = async (change: Partial<IntakePorts>) => {
    const { seen, call } = world(change);
    const response = await call();
    assertEquals(seen.asked, 0);
    return [response.status, (await response.json()).error];
  };
  assertEquals(await refused({ begin: () => Promise.resolve("off") }), [409, "off"]);
  assertEquals(await refused({ begin: () => Promise.resolve("too_many_readings") }), [
    429,
    "too_many_readings",
  ]);
  assertEquals(await refused({ ask: null }), [503, "not_configured"]);
});

Deno.test("sin la foto completa no hay lectura; un recorte que falta no la detiene", async () => {
  const noFull = world({
    download: (path) => Promise.resolve(path.includes("full") ? null : jpeg),
  });
  const failed = await noFull.call();
  assertEquals([failed.status, (await failed.json()).error], [502, "fotos_no_disponibles"]);
  assertEquals(noFull.seen.finished[0].error, "fotos_no_disponibles");
  const noZoom = world({
    download: (path) =>
      path.includes("zoom") ? Promise.reject(new Error("red")) : Promise.resolve(jpeg),
  });
  assertEquals((await noZoom.call()).status, 200);
  const notAPhoto = world({ download: () => Promise.resolve(new TextEncoder().encode("<html>")) });
  assertEquals((await notAPhoto.call()).status, 502);
});

Deno.test("una falla de Claude queda guardada con su código y sin su texto", async () => {
  const { seen, call } = world({
    ask: () => Promise.reject(Object.assign(new Error("detalle privado"), { status: 429 })),
  });
  const response = await call();
  const text = await response.text();
  assertEquals([response.status, JSON.parse(text).error], [502, "limite"]);
  assert(!text.includes("privado") && !JSON.stringify(seen.notes).includes("privado"));
  assertEquals(seen.finished[0], { stage: "see", reading: null, error: "limite" });
});

Deno.test("si la búsqueda demora más que la puerta, se contesta «sigue» y termina igual", async () => {
  let release = (_: Json) => {};
  const slow = new Promise<Json>((resolve) => release = resolve);
  let left: Promise<unknown> = Promise.resolve();
  const { seen, call } = world({
    ask: () => slow,
    background: (work) => left = work,
    searches: true,
  });
  const response = await call({ setId: SET, stage: "lookup", facts: {} }, {}, 5);
  assertEquals([response.status, await response.json()], [202, { pending: true }]);
  assertEquals(seen.finished, []);
  release({
    stop_reason: "end_turn",
    content: [{ type: "text", text: JSON.stringify({ found: false, source: "", facts: [] }) }],
  });
  await left;
  assertEquals(seen.finished.map((done) => [done.stage, done.error]), [["lookup", null]]);
});

Deno.test("la ficha encontrada va a guardarse entera y se contesta con su lugar en el catálogo", async () => {
  const kept = { clear: true, facts: {}, source: "https://example.com/f", modelSheet: { id: "x" } };
  const pages: unknown[] = [];
  const { call } = world({
    searches: true,
    set: {
      readingStatus: "seen",
      reading: { clear: true, facts: {}, source: null },
    },
    ask: () =>
      Promise.resolve({
        stop_reason: "end_turn",
        content: [{
          type: "text",
          text: JSON.stringify({
            found: true,
            source: "https://example.com/f",
            name: "Marlin 5 Gen 3",
            exact: true,
            facts: [
              ["brand", "Trek"],
              ["years", "2026"],
            ].map(([field, value]) => ({
              field,
              value,
              evidence: "en la ficha",
              on_the_sheet: true,
              on_this_bike: true,
            })),
          }),
        }],
      }),
    finish: (_, stage, result) => {
      pages.push([stage, result.page?.name, result.page?.facts.years?.value]);
      return Promise.resolve(kept);
    },
  });
  const response = await call({ setId: SET, stage: "lookup", facts: {} });
  assertEquals(response.status, 200);
  assertEquals(await response.json(), kept);
  assertEquals(pages, [["lookup", "Marlin 5 Gen 3", "2026"]]);
});

Deno.test("la ficha se busca sola al terminar de ver, sin hacer esperar a nadie", async () => {
  let release = (_: Json) => {};
  const slow = new Promise<Json>((resolve) => release = resolve);
  const later: Promise<unknown>[] = [];
  const asked: string[] = [];
  const { seen, call } = world({
    searches: true,
    ask: (_, stage) => {
      asked.push(stage);
      return stage === "see" ? Promise.resolve(answer()) : slow;
    },
    background: (work) => later.push(work),
  });
  const response = await call({ setId: SET, stage: "see", facts: { model: "Marlin" } });
  assertEquals(response.status, 200);
  assertEquals((await response.json()).facts.brand.value, "Trek");
  assertEquals([seen.begun, seen.finished.length], [["see", "lookup"], 1]);
  release({
    stop_reason: "end_turn",
    content: [{ type: "text", text: JSON.stringify({ found: false, source: "", facts: [] }) }],
  });
  await Promise.all(later);
  assertEquals(asked, ["see", "lookup"]);
  assertEquals(seen.finished.map((done) => [done.stage, done.error]), [["see", null], [
    "lookup",
    null,
  ]]);
});

Deno.test("de una foto que no sirve, o si ver falló, no se busca ninguna ficha", async () => {
  const unclear = world({ searches: true, ask: () => Promise.resolve(answer(false)) });
  await unclear.call();
  const failed = world({ searches: true, ask: () => Promise.reject(new Error("caído")) });
  await failed.call();
  assertEquals([unclear.seen.begun, failed.seen.begun], [["see"], ["see"]]);
});

Deno.test("quien pide la ficha mientras se busca recibe «sigue», y no parte otra", async () => {
  const { seen, call } = world({
    set: { reading: { clear: true, facts: {}, source: null }, readingStatus: "seen" },
    begin: () => Promise.resolve("already_searching"),
  });
  const response = await call({ setId: SET, stage: "lookup", facts: {} });
  assertEquals([response.status, await response.json()], [202, { pending: true }]);
  assertEquals(seen.asked, 0);
});
