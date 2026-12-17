import { assertEquals, assertStringIncludes } from "jsr:@std/assert@1";
import type { AgentAuthority, JsonObject, JsonValue } from "./contracts.ts";
import { cutName } from "./business_cut.ts";
import { cut } from "./business_cut_fixture.ts";
import { agentToolStatusLabel } from "./run_events.ts";
import { createSupabaseAgentToolExecutor } from "./tool_executor.ts";
import { createDefaultAgentToolRegistry } from "./tool_registry.ts";

// El negocio cortado por donde haga falta (2026-12-16). Todo inventado.

const tenantId = "22222222-2222-4222-8222-222222222222";
const authority: AgentAuthority = {
  userId: "11111111-1111-4111-8111-111111111111",
  tenantId,
  role: "admin",
  permissions: {},
  capabilities: ["ai.read.operational", "ai.read.sales", "ai.read.accounting"],
  authorityFingerprint: "a".repeat(64),
};

const asked: JsonObject = {
  measure: "sold",
  by: "month",
  split: null,
  start: "2026-08-01",
  end: "2026-10-16",
  filters: [],
  compare: "none",
  limit: 8,
};

async function ask(
  value: JsonValue | undefined,
  args: JsonObject = asked,
  who: AgentAuthority = authority,
) {
  const calls: { name: string; parameters: JsonObject }[] = [];
  const execution = await createSupabaseAgentToolExecutor({
    rpc: (name: string, parameters: JsonObject) => {
      calls.push({ name, parameters });
      return Promise.resolve({
        authorityTenantId: tenantId,
        asOf: "2026-10-16T18:00:00Z",
        status: "success",
        items: [value],
        resultCount: 1,
        hasMore: false,
        totalMatches: 1,
      });
    },
    // deno-lint-ignore no-explicit-any
  } as any).execute(
    { id: "1", name: "cut_business", arguments: args },
    who,
    new AbortController().signal,
  );
  return { execution, calls };
}

Deno.test("the model gets the rows and a name; the whole cut stays apart to be drawn", async () => {
  const { execution, calls } = await ask(cut());
  assertEquals(execution.succeeded, true);
  assertEquals(calls[0], {
    name: "assistant_cut_business_v1",
    parameters: {
      p_measure: "sold",
      p_by: "month",
      p_split: null,
      p_start: "2026-08-01",
      p_end: "2026-10-16",
      p_filters: [],
      p_compare: "none",
      p_limit: 8,
    },
  });
  assertEquals(JSON.parse(execution.outputText).items, [
    {
      cut: "sold-month-2026-08-01-2026-10-16",
      what: "Vendido por mes, ago – oct",
      unit: "clp",
      total: 600000,
      count: 30,
    },
    { label: "ago", value: 200000, count: 10 },
    { label: "sept", value: 300000, count: 15 },
    { label: "oct", value: 100000, count: 5, partial: true },
  ], "nothing empty travels");
  assertEquals(execution.result.resultCount, 3, "the receipt counts rows");
  assertEquals(execution.cut?.periods, cut().periods, "and the screen gets what it needs");
});

Deno.test("what is split, compared, filtered or left out reaches the model", async () => {
  const { execution } = await ask(cut({
    split: "group",
    compare: "previous",
    previousTotal: 450000,
    previousPeriod: "may – jul",
    filters: [{ by: "category", key: "x", label: "Repuestos de frenos", found: true }, {
      by: "customer",
      key: "nadie",
      label: "nadie",
      found: false,
    }],
    series: [{ key: "Servicio", label: "Servicios", value: 400000 }, {
      key: "Componentes",
      label: "Repuestos",
      value: 200000,
    }],
    rows: [{
      key: "a",
      label: "ago",
      value: 600000,
      count: 3,
      previous: 450000,
      parts: [400000, 200000],
    }],
    restGroups: 4,
    restValue: 12000,
  }));
  const items = JSON.parse(execution.outputText).items;
  assertEquals(
    items[0].cut,
    "sold-month-group-2026-08-01-2026-10-16-vs-previous-repuestos-de-frenos-nadie",
  );
  assertEquals(
    [
      items[0].previousTotal,
      items[0].previousPeriod,
      items[0].restGroups,
      items[0].restValue,
      items[0].filters,
    ],
    [450000, "may – jul", 4, 12000, "Repuestos de frenos, nadie (no aparece)"],
  );
  assertEquals(items[1].parts, { Servicios: 400000, Repuestos: 200000 });
  assertEquals(execution.result.hasMore, true);
});

Deno.test("a cut that is not one is never shown", async () => {
  for (
    const broken of <JsonObject[]> [
      { measure: "todo" },
      { by: "color" },
      { unit: "US$" },
      { start: "agosto" },
      { total: null },
      { rows: [{ key: "a", label: "ago", value: "mucho" }] },
      { rows: [{ key: "a", label: "ago", value: 1, parts: [1, 2] }] },
      { records: [{ title: null, kind: "x" }] },
    ]
  ) assertEquals((await ask(cut(broken))).execution.succeeded, false, JSON.stringify(broken));
  assertEquals((await ask(undefined)).execution.succeeded, false);
});

Deno.test("a bad question is turned away before reaching the database", async () => {
  for (
    const broken of <JsonObject[]> [
      { measure: "todo" },
      { by: "color" },
      { split: "color" },
      { start: "2026-13-01" },
      { start: "2026-10-17" },
      { compare: "siempre" },
      { limit: 25 },
      { filters: [{ by: "category" }] },
      { filters: [{ by: "category", key: " " }] },
      { filters: Array(4).fill({ by: "category", key: "frenos" }) },
    ]
  ) {
    const { execution, calls } = await ask(cut(), { ...asked, ...broken });
    assertEquals([execution.succeeded, calls.length], [false, 0], JSON.stringify(broken));
  }
});

Deno.test("who cannot see a figure is told so, and the database is not asked", async () => {
  const cashier = {
    ...authority,
    capabilities: ["ai.read.operational", "ai.read.sales"],
  } as AgentAuthority;
  const { execution, calls } = await ask(cut(), { ...asked, measure: "margin" }, cashier);
  assertEquals([execution.succeeded, calls.length], [false, 0]);
  assertStringIncludes(execution.outputText, "no tiene permiso para ver esa cifra");
  assertEquals((await ask(cut(), asked, cashier)).execution.succeeded, true, "sales, yes");
});

Deno.test("the tool is offered to everyone, with neutral values for what nobody said", () => {
  const registry = createDefaultAgentToolRegistry();
  const tool = registry.advertisedFor({
    ...authority,
    role: "employee",
    capabilities: ["ai.read.operational"],
  })
    .find((one) => one.name === "cut_business")!;
  assertStringIncludes(
    tool.description,
    "pide el corte que contesta esta pregunta, no el de siempre",
  );
  assertEquals(agentToolStatusLabel("cut_business"), "Sacando las cuentas…");
  assertEquals(
    cutName(cut({ split: "weekday", by: "hour", measure: "jobs" })),
    "jobs-hour-weekday-2026-08-01-2026-10-16",
  );
});
