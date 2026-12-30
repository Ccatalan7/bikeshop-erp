import { assertEquals } from "https://deno.land/std@0.168.0/testing/asserts.ts";
import {
  linkFromSearch,
  namesOneRecord,
  parseSayOutput,
  parseSayRequest,
  runTodaySay,
  sayMessage,
  type SayRequest,
} from "./today_say.ts";

const tenant = "00000000-0000-4000-8000-000000000001";
const ana = "00000000-0000-4000-8000-0000000000a1";
const beto = "00000000-0000-4000-8000-0000000000b1";
const today = "2026-12-16";

const request: SayRequest = {
  tenantId: tenant,
  text: "que beto llame mañana a elena y que alguien pida la cadena",
  team: [{ id: ana, name: "Ana" }, { id: beto, name: "Beto" }],
  me: ana,
  rows: [
    { key: "job:1:job_quote", title: "Presupuesto para Elena Vidal", detail: "Trek Marlin" },
    { key: "job:2:job_workshop", title: "Diego Paz · Giant Talon", detail: null },
  ],
};

const item = (values: Record<string, unknown>) => ({
  llave: null,
  titulo: "Pedir la cadena",
  persona: null,
  dia: null,
  hora: null,
  nota: null,
  sobre: null,
  ...values,
});

const answer = (value: unknown) => ({
  stop_reason: "end_turn",
  content: [{ type: "text", text: JSON.stringify(value) }],
  usage: { input_tokens: 900, output_tokens: 120 },
});

const deps = (value: unknown, find = () => Promise.resolve(null)) => ({
  createMessage: () => Promise.resolve(answer(value)),
  model: "claude-haiku-5-5",
  effort: "low",
  today,
  find,
});

Deno.test("la petición trae la frase, la lista y el equipo; con otra forma no entra", () => {
  const good = {
    tenant_id: tenant,
    text: "  llamar   a Ana ",
    rows: request.rows,
    team: request.team,
  };
  assertEquals(parseSayRequest(good)?.text, "llamar a Ana");
  assertEquals(parseSayRequest({ ...good, text: "x" }), null);
  assertEquals(parseSayRequest({ ...good, text: "a".repeat(701) }), null);
  assertEquals(parseSayRequest({ ...good, tenant_id: "otro" }), null);
  assertEquals(parseSayRequest({ ...good, rows: [{ key: "a b", title: "x" }] }), null);
  assertEquals(parseSayRequest({ ...good, team: [{ id: "1", name: "x" }] }), null);
  // Quien habla es alguien del equipo, o nadie.
  assertEquals(parseSayRequest({ ...good, me: beto })?.me, beto);
  assertEquals(parseSayRequest({ ...good, me: tenant })?.me, null);
});

Deno.test("los días van escritos con su nombre, y quien habla está marcado", () => {
  const sent = JSON.parse(sayMessage(request, today));
  assertEquals(sent.hoy, "2026-12-16, miércoles");
  assertEquals(sent.proximos_dias[0], "2026-12-17, jueves");
  assertEquals(sent.proximos_dias.length, 7);
  assertEquals(sent.equipo[0], { id: ana, nombre: "Ana", habla: true });
  assertEquals(sent.lista[1], { llave: "job:2:job_workshop", titulo: "Diego Paz · Giant Talon" });
});

Deno.test("una fila de la lista se reconoce por su llave y una sola vez", () => {
  const reading = parseSayOutput(
    JSON.stringify({
      es_pregunta: false,
      cosas: [
        item({
          llave: "job:1:job_quote",
          titulo: "Llamar a Elena",
          persona: beto,
          dia: "2026-12-17",
        }),
        item({ llave: "job:1:job_quote", titulo: "Otra vez Elena" }),
        item({ llave: "job:9:job_quote", titulo: "Pedir la cadena", sobre: "Diego" }),
      ],
    }),
    request,
    today,
  )!;
  assertEquals(reading.items.map((one) => one.key), ["job:1:job_quote", null]);
  // La fila conserva su propio título, y no busca su ficha: ya la tiene.
  assertEquals(reading.items[0].title, "Presupuesto para Elena Vidal");
  assertEquals(reading.items[0].about, null);
  assertEquals(reading.items[1].about, "Diego");
});

Deno.test("una persona ajena, un día que pasó y una hora imposible se caen", () => {
  const reading = parseSayOutput(
    JSON.stringify({
      es_pregunta: false,
      cosas: [item({ persona: tenant, dia: "2026-12-15", hora: "25:00" })],
    }),
    request,
    today,
  )!;
  assertEquals(reading.items[0].person, null);
  assertEquals(reading.items[0].day, null);
  assertEquals(reading.items[0].time, null);
});

Deno.test("una pregunta no deja nada en la lista", async () => {
  const result = await runTodaySay(deps({ es_pregunta: true, cosas: [] }), request);
  assertEquals(result.body, { ok: true, question: true, items: [] });
});

Deno.test("lo nuevo trae la ficha que se nombró; si buscarla falla, va sin ella", async () => {
  const link = { kind: "job" as const, id: "j2", label: "PG-2 · Giant Talon" };
  const value = { es_pregunta: false, cosas: [item({ sobre: "Diego" })] };
  const found = await runTodaySay(
    { ...deps(value), find: (about: string) => Promise.resolve(about === "Diego" ? link : null) },
    request,
  );
  assertEquals((found.body.items as Array<Record<string, unknown>>)[0].link, link);
  const lost = await runTodaySay(
    { ...deps(value), find: () => Promise.reject(new Error("sin red")) },
    request,
  );
  assertEquals(lost.status, 200);
  assertEquals((lost.body.items as Array<Record<string, unknown>>)[0].link, null);
});

Deno.test("lo que gastó se anota, y sólo si contestó", async () => {
  const spent: number[] = [];
  const track = { spent: (_usage: unknown, microusd: number) => void spent.push(microusd) };
  await runTodaySay({ ...deps({ es_pregunta: false, cosas: [item({})] }), ...track }, request);
  assertEquals(spent.length, 1);
  assertEquals(spent[0] > 0, true);
  await runTodaySay(
    { ...deps({}), ...track, createMessage: () => Promise.reject(new Error("caído")) },
    request,
  );
  assertEquals(spent.length, 1);
});

Deno.test("si el modelo no contesta o contesta otra cosa, se dice y no se guarda nada", async () => {
  const down = await runTodaySay(
    { ...deps({}), createMessage: () => Promise.reject(new Error("caído")) },
    request,
  );
  assertEquals(down.status, 502);
  const odd = await runTodaySay(deps({ otra: 1 }), request);
  assertEquals(odd.body, { ok: false, error: "sin_respuesta" });
  assertEquals(odd.failure, "respuesta_invalida");
  // El registro no lleva lo que se dijo.
  assertEquals(JSON.stringify(odd.log).includes("beto"), false);
});

Deno.test("se enlaza un trabajo abierto o un cliente, y entre dos no se adivina", () => {
  const job = (id: string, status: string) => ({
    id,
    status,
    job_number: "PG-7",
    bike_label: "Trek",
  });
  const result = (jobs: unknown[], customers: unknown[] = []) => ({
    kinds: { job: { rows: jobs }, customer: { rows: customers } },
  });
  assertEquals(linkFromSearch(result([job("a", "EN_PAUSA"), job("b", "ENTREGADO")])), {
    kind: "job",
    id: "a",
    label: "PG-7 · Trek",
  });
  assertEquals(linkFromSearch(result([job("a", "EN_PAUSA"), job("b", "PENDIENTE")])), null);
  assertEquals(linkFromSearch(result([job("b", "ENTREGADO")], [{ id: "c", name: "Diego Paz" }])), {
    kind: "customer",
    id: "c",
    label: "Diego Paz",
  });
  assertEquals(linkFromSearch(result([])), null);
  // Lo que se encontró corrigiendo una letra no se enlaza.
  assertEquals(
    linkFromSearch({ ...result([], [{ id: "c", name: "Elena Vidal" }]), corrected: "vidal" }),
    null,
  );
  assertEquals(linkFromSearch(null), null);
});

Deno.test("un nombre suelto no alcanza para enlazar; dos palabras o un folio sí", () => {
  assertEquals(namesOneRecord("Diego"), false);
  assertEquals(namesOneRecord("la Giant"), true);
  assertEquals(namesOneRecord("Diego Giant"), true);
  assertEquals(namesOneRecord("PG-00123"), true);
});
