import { assert, assertEquals } from "jsr:@std/assert@1";
import { decodeBase64 } from "https://deno.land/std@0.224.0/encoding/base64.ts";
import { type BikePhotoField, bikePhotoFields, cleanValue } from "../_shared/bike_intake_read.ts";
import { claudeRoutes } from "../_shared/claude_models.ts";
import { sampleBikePhotos } from "./bike_photos.ts";
import { type ExamDependencies, runExamAnswer } from "./exam.ts";
import { sampleDocuments } from "./fixtures.ts";

const TICKET = { answerId: "9f260600-0000-4000-8000-000000000001", token: "d".repeat(64) };
const TENANT = "9f260600-0000-4000-8000-00000000000a";
const OWNER = "9f260600-0000-4000-8000-00000000000b";
const ENV: Record<string, string> = {
  ANTHROPIC_API_KEY: "clave-de-prueba",
  SUPABASE_URL: "https://project.supabase.co",
  SUPABASE_PUBLISHABLE_KEYS: JSON.stringify({ default: "sb_publishable_hosted_test" }),
  AI_AGENT_RUNTIME_ATTESTATION_KID: "runtime-test",
  AI_AGENT_RUNTIME_ATTESTATION_KEY_HEX: "11".repeat(32),
  AI_AGENT_RUNTIME_ATTESTATION_AUDIENCE: "supabase:projectref:assistant-runtime",
  AI_AGENT_AUDIT_HMAC_KEY: "unit-test-hmac-key-".repeat(2),
  AI_AGENT_MODEL_PRICING_JSON: JSON.stringify({
    "x-model": { inputMicrousdPerMillionTokens: 1, outputMicrousdPerMillionTokens: 1 },
  }),
};

type Json = Record<string, unknown>;

/// Una base que canjea ese boleto y contesta lo que lee el asistente.
function deps(ticket: Json | null, options: {
  api?: (body: Json) => Response;
  message?: (params: Json) => Promise<Json>;
  read?: (name: string) => Json;
} = {}) {
  const calls: { fn: string; args: Json }[] = [];
  const asked: Json[] = [];
  const outside: string[] = [];
  const models = Object.fromEntries(claudeRoutes.map((route) => [route, "claude-haiku-5-5"]));
  const value: ExamDependencies = {
    getEnv: (name) => ENV[name],
    rpc: (fn, args) => {
      calls.push({ fn, args });
      const data = fn === "redeem_claude_exam_answer"
        ? ticket
        : fn === "claude_models_v1"
        ? { version: 1, models, prices: {} }
        : fn === "claude_exam_call_v1"
        ? options.read?.(String(args.p_name)) ?? reads(String(args.p_name))
        : { ok: true };
      return Promise.resolve({ data, error: null });
    },
    fetchImpl: (input, init = {}) => {
      outside.push(String(input));
      const body = JSON.parse(String(init.body));
      asked.push(body);
      return Promise.resolve(options.api!(body));
    },
    createMessage: options.message
      ? (params) => {
        asked.push(params);
        return options.message!(params);
      }
      : () => Promise.reject(new Error("no debía llamarse")),
  };
  const finished = () => calls.find((call) => call.fn === "finish_claude_exam_answer")!.args;
  return { value, calls, asked, outside, finished };
}

function reads(name: string): Json {
  return name === "assistant_get_authority_v1"
    ? {
      data: {
        authorityTenantId: TENANT,
        actorUserId: OWNER,
        role: "admin",
        permissions: {},
        capabilities: ["ai.read.operational"],
        authorityFingerprint: "a".repeat(64),
        asOf: "2026-12-22T12:00:00Z",
      },
    }
    : { error: { code: "42501", message: "no" } };
}

const reply = (body: Json, content: unknown[], stop = "end_turn") =>
  new Response(JSON.stringify({
    type: "message",
    role: "assistant",
    model: body.model,
    content,
    stop_reason: stop,
    usage: { input_tokens: 1_000, output_tokens: 100 },
  }));
const question = {
  ruta: "assistant_fast",
  prueba: "assistant",
  modelo: "claude-sonnet-5-6",
  pregunta: "cuantos trabajos hay en el taller?",
  entrada: {},
};

Deno.test("contesta como el asistente, con el modelo de la prueba y la base en sólo lectura", async () => {
  const run = deps(question, {
    api: (body) => reply(body, [{ type: "text", text: "Hay **7 trabajos**." }]),
  });
  const outcome = await runExamAnswer(run.value, TICKET);
  assertEquals([outcome.state, outcome.route], ["done", "assistant_fast"]);
  assertEquals(run.asked.map((body) => body.model), ["claude-sonnet-5-6"]);
  assert(JSON.stringify(run.asked[0].messages).includes("cuantos trabajos hay en el taller?"));
  assertEquals(run.outside, ["https://api.anthropic.com/v1/messages"], "no sale a otra parte");
  // Ni una función de la base fuera de la lectura que se deshace.
  assertEquals(
    [...new Set(run.calls.map((call) => call.fn))].sort(),
    [
      "claude_exam_call_v1",
      "claude_models_v1",
      "finish_claude_exam_answer",
      "redeem_claude_exam_answer",
    ],
  );
  const read = run.calls.filter((call) => call.fn === "claude_exam_call_v1");
  assert(read.every((call) => call.args.p_answer_id === TICKET.answerId));
  const finished = run.finished();
  assertEquals(finished.p_answer, "Hay **7 trabajos**.");
  assertEquals(finished.p_error_code, null);
  // 1.000 de entrada a US$2 y 100 de salida a US$10 por millón.
  assertEquals(finished.p_cost_usd, 0.003);
  assertEquals(finished.p_usage, { input: 1000, cached: 0, written: 0, output: 100, calls: 1 });
});

Deno.test("pedir una herramienta que no existe es culpa del modelo", async () => {
  const run = deps(question, {
    api: (body) =>
      reply(body, [{ type: "tool_use", id: "t1", name: "no_existe", input: {} }], "tool_use"),
  });
  await runExamAnswer(run.value, TICKET);
  assertEquals(run.finished().p_error_code, "provider_invalid_response_502");
});

Deno.test("si la API rechaza el pedido, queda el motivo exacto", async () => {
  const run = deps(question, {
    api: () =>
      new Response(
        JSON.stringify({
          type: "error",
          error: { type: "invalid_request_error", message: "messages.3: thinking block" },
        }),
        { status: 400 },
      ),
  });
  assertEquals((await runExamAnswer(run.value, TICKET)).state, "failed");
  assertEquals(run.finished().p_error_code, "provider_rejected_400_messages");
  assertEquals(run.finished().p_answer, null);
});

Deno.test("un boleto que la base no canjea no gasta nada", async () => {
  const run = deps(null);
  assertEquals(await runExamAnswer(run.value, TICKET), { state: "ignored" });
  assertEquals(run.calls.length, 1);
});

const said = (value: unknown) => ({
  stop_reason: "end_turn",
  content: [{ type: "text", text: typeof value === "string" ? value : JSON.stringify(value) }],
  usage: { input_tokens: 1_000, output_tokens: 100 },
});
const sample = (ruta: string, entrada: Json, modelo = "claude-haiku-5-5") => ({
  ruta,
  prueba: "fixtures",
  modelo,
  pregunta: null,
  entrada,
});

Deno.test("los ejemplos pasan por la función de verdad, con el modelo de la prueba", async () => {
  const search = deps(sample("search_interpret", { consulta: "arriendo de marzo" }), {
    message: () =>
      Promise.resolve(said({
        destino: null,
        busqueda: {
          clase: "expense",
          palabras: "arriendo",
          mes: 3,
          anio: null,
          monto: null,
          estado: null,
          confianza: "alta",
        },
      })),
  });
  await runExamAnswer(search.value, TICKET);
  assertEquals(search.finished().p_output, {
    destination: null,
    search: { text: "gastos arriendo marzo", kind: "expense", confidence: "alta" },
    nothing: false,
  });
  assertEquals(search.finished().p_cost_usd, 0.00015);

  const read = deps(sample("task_read", { image: "factura" }, "claude-sonnet-5-6"), {
    message: () => Promise.resolve(said('```json\n{"numero":"48213","total":67830}\n```')),
  });
  await runExamAnswer(read.value, TICKET);
  assertEquals(read.finished().p_output, { numero: "48213", total: 67830 });
  assertEquals(read.asked[0].model, "claude-sonnet-5-6");
  assert(
    JSON.stringify(read.asked[0].messages).includes(sampleDocuments.factura.data.slice(0, 60)),
  );

  const promise = deps(sample("transfer_receipt", { text: "mañana les transfiero" }), {
    message: () =>
      Promise.resolve(said({
        completed: false,
        amount: null,
        day: null,
        reference: null,
        order_number: null,
      })),
  });
  await runExamAnswer(promise.value, TICKET);
  assertEquals(promise.finished().p_output, { completed: false });

  const refused = deps(sample("task_text", { system: "x", text: "y" }), {
    message: () => Promise.resolve({ stop_reason: "refusal", content: [], usage: {} }),
  });
  await runExamAnswer(refused.value, TICKET);
  assertEquals(refused.finished().p_error_code, "rechazo");
});

Deno.test("la foto de una bici se lee como al recibirla", async () => {
  const photo = deps(sample("bike_photo_read", { image: "catalogo" }, "claude-sonnet-5-6"), {
    message: () =>
      Promise.resolve(said({
        clear: true,
        facts: [
          { field: "brand", value: "Specialized", evidence: "letras del tubo", confidence: "high" },
          { field: "wheel", value: "29", evidence: "se ve grande", confidence: "low" },
        ],
      })),
  });
  await runExamAnswer(photo.value, TICKET);
  assertEquals(photo.finished().p_output, {
    clear: true,
    facts: { brand: "Specialized", wheel: '29"' },
    probable: ["wheel"],
  });
  assertEquals(photo.asked.map((body) => body.model), ["claude-sonnet-5-6"], "sin buscar la ficha");
  assert(JSON.stringify(photo.asked[0].messages).includes(sampleBikePhotos.catalogo));

  const cut = deps(sample("bike_photo_read", { image: "taller" }), {
    message: () => Promise.resolve({ stop_reason: "refusal", content: [], usage: {} }),
  });
  await runExamAnswer(cut.value, TICKET);
  assertEquals([cut.finished().p_output, cut.finished().p_error_code], [null, "rechazo"]);
});

Deno.test("lo que se espera de cada foto se puede contestar", async () => {
  const sql = await Deno.readTextFile(
    new URL(
      "../../migrations/20261222115000_bike_photo_read_has_its_exam.sql",
      import.meta.url,
    ),
  );
  const expected = Object.fromEntries(
    [...sql.matchAll(/\('([a-z_]+)', '(\{"contains":\{"clear"[^']*)'\)/gu)]
      .map(([, name, answer]) => [name, JSON.parse(answer) as Record<string, Json>]),
  );
  assertEquals(Object.keys(expected).sort(), Object.keys(sampleBikePhotos).sort());
  for (const [name, photo] of Object.entries(sampleBikePhotos)) {
    assertEquals([...decodeBase64(photo).slice(0, 2)], [0xff, 0xd8], `${name} es un JPEG`);
    const { facts, words = {}, never = {}, absent = [] } = expected[name];
    const named = [facts, words, never].flatMap((part) => Object.keys(part));
    for (const field of [...named, ...absent as unknown as string[]]) {
      assert(bikePhotoFields.includes(field as BikePhotoField), `${name}: ${field}`);
    }
    // Un valor que la lectura descarta sería un ejemplo que nadie puede acertar.
    for (const [field, values] of Object.entries(facts) as [BikePhotoField, string[]][]) {
      for (const value of values) assert(cleanValue(field, value), `${name}: ${field} ${value}`);
    }
  }
});

Deno.test("cada imagen y cada ruta que nombra la base existe aquí", async () => {
  const sql = await Deno.readTextFile(
    new URL("../../migrations/20261222070000_claude_models_in_one_place.sql", import.meta.url),
  );
  const images = [...sql.matchAll(/\{"image":"([a-z_]+)"\}/gu)].map((match) => match[1]);
  assertEquals([...images].sort(), Object.keys(sampleDocuments).sort());
  const samples = [...sql.matchAll(/^ {2}\('([a-z_]+)', '[a-z_]+', '\{/gmu)].map((match) =>
    match[1]
  );
  for (const route of new Set(samples)) {
    const run = deps(sample(route, {}), { message: () => Promise.resolve(said({})) });
    if (route === "assistant_research") continue;
    await runExamAnswer(run.value, TICKET);
    assert(run.finished().p_error_code !== "sin_prueba", route);
  }
});
