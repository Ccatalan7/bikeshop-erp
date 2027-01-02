import { assert, assertEquals, assertStringIncludes } from "jsr:@std/assert@1";
import type { AgentAuthority, JsonObject } from "./contracts.ts";
import { dataQueryLabel, InvestigationEvidence } from "./data_tools.ts";
import { agentToolStatusLabel } from "./run_events.ts";
import { type AgentRpcClient, SupabaseUserDataError } from "./supabase_user_data.ts";
import {
  type AgentToolExecutionContext,
  createSupabaseAgentToolExecutor,
} from "./tool_executor.ts";
import { createDefaultAgentToolRegistry } from "./tool_registry.ts";

// Averiguar en la base por su cuenta (R-137). Todo inventado.

const tenantId = "22222222-2222-4222-8222-222222222222";
const reader: AgentAuthority = {
  userId: "11111111-1111-4111-8111-111111111111",
  tenantId,
  role: "owner",
  permissions: {},
  capabilities: [
    "ai.read.operational",
    "ai.read.sales",
    "ai.read.purchases",
    "ai.read.accounting",
    "ai.read.data",
  ],
  authorityFingerprint: "a".repeat(64),
};
const context: AgentToolExecutionContext = {
  runId: "33333333-3333-4333-8333-333333333333",
  providerAttemptNo: 1,
  providerCallHash: "b".repeat(64),
  argumentsHash: "c".repeat(64),
  currentUserMessage: "¿Cuántos diagnósticos faltan?",
  lease: { leaseToken: "44444444-4444-4444-8444-444444444444", fenceToken: 3 },
};

interface Asked {
  name: string;
  parameters: JsonObject;
}

function clientWith(answer: unknown): { client: AgentRpcClient; asked: Asked[] } {
  const asked: Asked[] = [];
  return {
    asked,
    client: {
      rpc(name, parameters) {
        asked.push({ name, parameters });
        return answer instanceof Error ? Promise.reject(answer) : Promise.resolve(answer);
      },
    },
  };
}

async function query(
  sql: string,
  answer: unknown,
  withContext: AgentToolExecutionContext = context,
) {
  const plain = clientWith(new Error("la consulta no va por el cliente sin firma"));
  const signed = clientWith(answer);
  const execution = await createSupabaseAgentToolExecutor(plain.client, {
    signedClient: signed.client,
  }).execute(
    { id: "q", name: "query_data", arguments: { purpose: "Contando", sql, limit: 50 } },
    reader,
    new AbortController().signal,
    withContext,
  );
  assertEquals(plain.asked.length, 0);
  return { execution, output: JSON.parse(execution.outputText), asked: signed.asked };
}

Deno.test("sólo se le ofrecen a quien la base dejó averiguar", () => {
  const names = (authority: AgentAuthority) =>
    createDefaultAgentToolRegistry().advertisedFor(authority).map((tool) => tool.name);
  assert(names(reader).includes("explore_data") && names(reader).includes("query_data"));
  const without = names({
    ...reader,
    capabilities: reader.capabilities.filter((capability) => capability !== "ai.read.data"),
  });
  assert(!without.includes("explore_data") && !without.includes("query_data"));
});

Deno.test("la consulta va firmada con la corrida, y vuelve con las columnas una sola vez", async () => {
  const { execution, output, asked } = await query(
    "select j.job_number, s.name from mechanic_jobs j join job_statuses s on s.id = j.status_id;",
    {
      status: "ok",
      rows: [{ job_number: "PG-1", name: "Pendiente" }, { job_number: "PG-2", name: "En curso" }],
      rowCount: 2,
      more: true,
      ms: 12,
    },
  );
  assertEquals(asked, [{
    name: "assistant_query_data_v2",
    parameters: {
      p_tenant_id: tenantId,
      p_actor_user_id: reader.userId,
      p_authority_fingerprint: reader.authorityFingerprint,
      p_run_id: context.runId,
      p_lease_token: context.lease!.leaseToken,
      p_fence_token: 3,
      p_query:
        "select j.job_number, s.name from mechanic_jobs j join job_statuses s on s.id = j.status_id",
      p_tables: ["job_statuses", "mechanic_jobs"],
      p_calculations: [],
      p_limit: 50,
    },
  }]);
  assertEquals(output, {
    status: "ok",
    columns: ["job_number", "name"],
    rows: [["PG-1", "Pendiente"], ["PG-2", "En curso"]],
    more: true,
    scope: {
      limit: 50,
      maxBytes: 24000,
      covers: "Resultado del SELECT. more sólo detecta recortes posteriores al propio SQL.",
    },
  });
  assertEquals([execution.succeeded, execution.result.resultCount], [true, 2]);
});

Deno.test("una consulta que no pasa vuelve con el motivo, sin llegar a la base", async () => {
  const { execution, output, asked } = await query("delete from products", { status: "ok" });
  assertEquals(asked.length, 0);
  assertEquals(output.status, "retry");
  assertStringIncludes(output.reason, "sólo se puede leer");
  assertEquals(execution.failureCode, "tool_arguments_invalid");
});

Deno.test("lo que dice la base le sirve al modelo para corregir", async () => {
  const wrong = await query("select nombre from products", {
    status: "sql_error",
    code: "42703",
    message: 'column "nombre" does not exist',
    hint: 'Perhaps you meant to reference the column "products.name".',
  });
  assertEquals(wrong.output, {
    status: "retry",
    reason:
      'column "nombre" does not exist. Perhaps you meant to reference the column "products.name".',
  });
  const unknown = await query("select * from productos", {
    status: "unknown_name",
    names: ["productos"],
  });
  assertStringIncludes(unknown.output.reason, "productos");
  assertStringIncludes(unknown.output.reason, "explore_data");
  // Una fila que no cabe no es «no hay nada».
  for (const status of ["too_big", "too_wide", "too_slow"]) {
    assertEquals((await query("select 1 as uno", { status })).output.status, "retry");
  }
});

Deno.test("si la base no responde, lo dice y la respuesta sigue", async () => {
  const down = await query(
    "select 1 as uno",
    new SupabaseUserDataError("rpc_unavailable", true, undefined, "assistant_query_data_v2"),
  );
  assertEquals(down.output.status, "unavailable");
  assertEquals(down.execution.failureCode, "tool_source_unavailable");
  const { lease: _lease, ...withoutLease } = context;
  assertEquals((await query("select 1 as uno", { status: "ok" }, withoutLease)).asked.length, 0);
});

Deno.test("mirar qué hay pasa las palabras y no muestra de qué taller es", async () => {
  const { client, asked } = clientWith({
    authorityTenantId: tenantId,
    asOf: "2026-12-19T09:00:00.000Z",
    tables: [{ name: "products", columns: "id uuid\nname text" }],
    calculations: [],
    otherTables: ["product_brands"],
    otherCalculations: [],
    unknown: [],
  });
  const execution = await createSupabaseAgentToolExecutor(client).execute(
    { id: "e", name: "explore_data", arguments: { words: [" consumible ", ""], names: [] } },
    reader,
    new AbortController().signal,
    context,
  );
  assertEquals(asked, [{
    name: "assistant_explore_data_v1",
    parameters: { p_words: ["consumible"], p_names: [] },
  }]);
  assertEquals(execution.result.resultCount, 1);
  assert(!execution.outputText.includes(tenantId));
  const other = clientWith({ authorityTenantId: reader.userId, tables: [] });
  const foreign = await createSupabaseAgentToolExecutor(other.client).execute(
    { id: "e", name: "explore_data", arguments: { words: ["x1"], names: [] } },
    reader,
    new AbortController().signal,
    context,
  );
  assertEquals(foreign.succeeded, false);
});

Deno.test("mientras corre se ve qué está averiguando", () => {
  assertEquals(
    agentToolStatusLabel("query_data", { purpose: "Contando los\n diagnósticos  pendientes." }),
    "Contando los diagnósticos pendientes…",
  );
  assertEquals(agentToolStatusLabel("query_data", {}), "Buscando en los datos…");
  assertEquals(dataQueryLabel("no"), undefined);
  const long = dataQueryLabel("Comparando lo comprado a cada proveedor ".repeat(6))!;
  assert(long.length <= 80 && long.endsWith("…") && !long.includes("  "), long);
  assertEquals(
    agentToolStatusLabel("search_inventory", { purpose: "otra cosa" }),
    "Revisando el inventario…",
  );
});

Deno.test("el catálogo distingue una agenda, la franja de totales y una búsqueda", () => {
  const tools = createDefaultAgentToolRegistry().advertisedFor(reader);
  const description = (name: string) => tools.find((tool) => tool.name === name)!.description;
  assertStringIncludes(description("list_today"), "omite lo postergado");
  assertStringIncludes(description("list_today"), "a lo sumo 20");
  assertStringIncludes(description("get_business_snapshot"), "totales explícitos");
  assert(!description("get_business_snapshot").includes("nunca cuentes trabajos"));
  assertStringIncludes(description("search_workshop_jobs"), "página de coincidencias");
  assertStringIncludes(description("rank_purchase_suppliers"), "Ordena proveedores");
  assertStringIncludes(description("cut_business"), "montos por proveedor");
});

Deno.test("ni un rechazo, ni otra fuente, ni una página truncada contrastan un ranking", async () => {
  const evidence = new InvestigationEvidence([], null);
  const ordered = "select kind, count(*) n from parts group by kind order by n desc";
  const record = async (sql: string, more = false, status = "ok") => {
    const { execution } = await query(sql, { status, rows: [{ kind: "A", n: 7 }], more });
    evidence.record({ id: "q", name: "query_data", arguments: { sql } }, execution);
  };
  await record(ordered);
  await record(ordered + ";");
  await record("select id from other");
  await record("select id from parts", false, "too_slow");
  await record("select kind from parts", true);
  assert(evidence.pending);
  assertStringIncludes(evidence.review("Gana A")!.reason, "detalle original");
  assertStringIncludes(evidence.review("Gana A")!.limitation!, "primer lugar");
  assertEquals(evidence.review("Anótalo como dos pagos en la misma venta.")!.limitation, undefined);
  await record("select kind, id from parts");
  assert(!evidence.pending);
  assertEquals(evidence.review("Gana A"), undefined);
});

Deno.test("el resumen y la descripción de tablas no cuentan como una lectura actual", async () => {
  const evidence = new InvestigationEvidence([], "El saldo anterior era 23.");
  assert(evidence.review("Quedan 23.")?.echo);
  assert(!evidence.review("De las 23, faltan 7.")?.echo);
  assertEquals(evidence.review("De acuerdo."), undefined);
  const call = { id: "e", name: "explore_data", arguments: { names: [], words: ["saldo"] } };
  const { client } = clientWith({ authorityTenantId: tenantId, tables: [], calculations: [] });
  const result = await createSupabaseAgentToolExecutor(client).execute(
    call,
    reader,
    new AbortController().signal,
    context,
  );
  evidence.record(call, result);
  assert(evidence.review("Ese dato no se registra."));
});

Deno.test("explicar cómo se hace no promete ningún total", async () => {
  const steps = "1. Toca «Nuevo trabajo».\n2. Toca «Seguir en el celular».\n3. «Recibir».";
  const call = { id: "m", name: "search_shop_manual", arguments: { query: "ingresar", limit: 1 } };
  const { client } = clientWith({
    authorityTenantId: tenantId,
    asOf: "2026-12-23T12:00:00Z",
    status: "success",
    items: [{
      entityId: reader.userId,
      area: "recepcion",
      title: "Cómo se recibe",
      body: ["Se recibe hasta las 18 y se cobra $4.000 por rueda."],
      why: null,
      saidBy: "el equipo del taller",
      saidOn: "2026-12-16",
      confirmed: true,
    }],
    resultCount: 1,
    hasMore: true,
    totalMatches: 12,
  });
  const manual = await createSupabaseAgentToolExecutor(client).execute(
    call,
    reader,
    new AbortController().signal,
  );
  assert(manual.succeeded);
  const evidence = new InvestigationEvidence([], null);
  evidence.record(call, manual);
  // El manual trajo una de doce fichas, y los pasos van numerados.
  assertEquals(evidence.review(steps), undefined);
  // Volver a explicar en pasos no es repetir una cifra del hilo.
  const again = new InvestigationEvidence([{ role: "assistant", text: steps }], null);
  assertEquals(again.review("1. «Código QR».\n2. Léelo con la cámara."), undefined);
  assert(again.review("Quedan 23 y se cobra $4.000.") === undefined);
  // Lo que trae el manual está al día aunque ya se haya dicho; otra cifra, no.
  const said = [{ role: "assistant" as const, text: "Se cobra $4.000 y quedan 23." }];
  assert(new InvestigationEvidence(said, null).review("Se cobra $4.000.")?.echo);
  const fresh = new InvestigationEvidence(said, null);
  fresh.record(call, manual);
  assertEquals(fresh.review("Se cobra $4.000."), undefined);
  assert(fresh.review("Quedan 23.")?.echo);
});

Deno.test("un día del calendario no es una cifra repetida", () => {
  // «¿Hasta qué hora se atiende hoy, y se abre el 1 de enero?»: el hilo traía un 1 y
  // un 2 de otras cosas, y la respuesta terminó en «No pude comprobar la cifra».
  const said = [{
    role: "assistant" as const,
    text: "Devuelve 1 cámara. Hay 2 ventas y quedan 29.",
  }];
  const evidence = new InvestigationEvidence(said, null);
  for (
    const answer of [
      "Hoy se atiende hasta las 19:00 y el viernes 1 de enero está cerrado. Abre el sábado 2, de 10:30 a 15:30.",
      "Llega el 2 de enero de 2027, o el 29 dic.",
      "La entregaron el 29/12.",
    ]
  ) assertEquals(evidence.review(answer), undefined, answer);
  // Una cantidad de verdad se sigue comprobando.
  assert(evidence.review("Quedan 2.")?.echo);
  assert(evidence.review("Quedan 29 desde el 1 de enero.")?.echo);
  assert(evidence.review("Hay 1 mayorista y 2 martillos.")?.echo);
});

Deno.test("lo que el servidor leyó para el turno está al día", () => {
  const said = [{
    role: "assistant" as const,
    text: "El trabajo va en $44.000 y quedan 3 cámaras.",
  }];
  const now = [{ jobNumber: "PG-00001", total: "$44.000" }, {
    open: ["martes 29-12 de 10:30 a 19:00"],
  }];
  const evidence = new InvestigationEvidence(said, null, now);
  assertEquals(evidence.review("Va en $44.000."), undefined);
  assert(evidence.review("Quedan 3 cámaras.")?.echo);
});

Deno.test("una lista truncada no verifica una cifra, un resumen completo sí", async () => {
  const call = { id: "page", name: "search_customers", arguments: { query: "prueba", limit: 1 } };
  const { client } = clientWith({
    authorityTenantId: tenantId,
    asOf: "2026-12-19T12:00:00Z",
    status: "success",
    items: [{
      entityId: reader.userId,
      name: "Prueba",
      isActive: true,
      updatedAt: "2026-12-18T12:00:00Z",
    }],
    resultCount: 1,
    hasMore: true,
    totalMatches: 1,
  });
  const page = await createSupabaseAgentToolExecutor(client).execute(
    call,
    reader,
    new AbortController().signal,
  );
  assert(page.succeeded);
  const output = JSON.parse(page.outputText);
  assertEquals(output.totalMatches, null);
  assertEquals(output.scope.limit, 1);
  assert(!page.outputText.includes(reader.userId));
  const evidence = new InvestigationEvidence([], null);
  evidence.record(call, page);
  const provisional = evidence.review("Hay 1.");
  assert(provisional);
  assertEquals(provisional.limitation, "El total sigue sin confirmar.");
  const sql = "select count(*) from customers";
  const checked = await query(sql, { status: "ok", rows: [{ n: 4 }], more: false });
  evidence.record({ id: "q", name: "query_data", arguments: { sql } }, checked.execution);
  assertEquals(evidence.review("Hay 4."), undefined);
  // Contar lo que alguien escribió no es dar un total.
  const chat = new InvestigationEvidence([], null);
  chat.record(call, page);
  const told = chat.review("Fue el 17-12: la cadena le salta en su bici de 7 velocidades.");
  assert(told && told.limitation === undefined);
});

Deno.test("lo que le sirve a una bici no es un total por confirmar", () => {
  const fit = { id: "fit", name: "what_fits", arguments: { wheel: "26" } };
  const board = {
    succeeded: true,
    outputText: '{"bike": {"wheel": "aro 26"}, "parts": [{"part": "cámara", "inStock": 6}]}',
    result: { resultCount: 6, status: "success", hasMore: true },
  } as unknown as Parameters<InvestigationEvidence["record"]>[1];
  const answer = "Hay 6 cámaras de 26 en stock.";
  const evidence = new InvestigationEvidence([], null);
  evidence.record(fit, board);
  assertEquals(evidence.review(answer), undefined);
  // Repetir lo que recién leyó no es repetir el historial.
  const again = new InvestigationEvidence([{ role: "assistant", text: answer }], null);
  again.record(fit, board);
  assertEquals(again.review(answer), undefined);
});
