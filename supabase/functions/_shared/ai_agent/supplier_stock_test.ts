import { assertEquals } from "jsr:@std/assert@1";
import type { AgentAuthority, AgentCapability, JsonObject } from "./contracts.ts";
import { SearchPrivacy } from "./search_privacy.ts";
import type { AgentRpcClient } from "./supabase_user_data.ts";
import {
  type AgentToolClock,
  type AgentToolExecutionContext,
  createSupabaseAgentToolExecutor,
} from "./tool_executor.ts";
import type { AgentClientToolBridge } from "./client_tools.ts";
import { createDefaultAgentToolRegistry } from "./tool_registry.ts";
import type {
  SupplierStoreReader,
  SupplierStoreReadInput,
} from "../supplier_catalog/store_reader.ts";

const tenantId = "22222222-2222-4222-8222-222222222222";
const feedSupplier = "33333333-3333-4333-8333-333333333331";
const storeSupplier = "33333333-3333-4333-8333-333333333332";
const authority: AgentAuthority = {
  userId: "11111111-1111-4111-8111-111111111111",
  tenantId,
  role: "admin",
  permissions: {},
  capabilities: ["ai.read.operational", "ai.read.purchases"],
  authorityFingerprint: "a".repeat(64),
};

function feedItem(readAt: string): JsonObject {
  return {
    entityId: feedSupplier,
    source: "feed",
    supplierName: "MKR Imports",
    readAt,
    feedStatus: "ok",
    accountDiscountPercent: 5,
    totalMatches: 2,
    offers: [
      {
        name: "Eje de Motor SELLADO VP , 68/118mm",
        brand: "VP Components",
        sku: "E215",
        stock: 1226,
        listNet: 7549,
        offerNet: null,
        stockChangedAt: null,
      },
    ],
  };
}

function storeItem(overrides: JsonObject = {}): JsonObject {
  return {
    entityId: storeSupplier,
    source: "store",
    order: "011",
    supplierName: "Droppbike",
    website: "https://droppbike.cl/",
    method: null,
    detectedAt: null,
    consecutiveFailures: 0,
    recentReading: null,
    ...overrides,
  };
}

function envelope(items: JsonObject[], tenant = tenantId): JsonObject {
  return {
    authorityTenantId: tenant,
    asOf: new Date().toISOString(),
    status: "success",
    items,
    resultCount: items.length,
    hasMore: false,
    totalMatches: items.length,
  };
}

interface SetupExtras {
  /// La misma pregunta con los otros nombres de la pieza, como la da la base.
  otherNames?: JsonObject[string];
  /// Lo que contesta el servidor al leer una tienda.
  serverReading?: Awaited<ReturnType<SupplierStoreReader["read"]>>;
  /// Lo que la app lleva anotado para un pedido, en cada consulta.
  browserReadings?: (requestId: string, poll: number) => JsonObject[];
  /// El otro equipo de la tienda: qué id recibe el pedido (null si la base lo
  /// rechaza) y si alguien lo tomó.
  elsewhere?: { requestId: string | null; claimed: (poll: number) => boolean };
  browserTenant?: string;
  clock?: AgentToolClock;
}

function setup(items: JsonObject[], tenant = tenantId, extras: SetupExtras = {}) {
  const rpcCalls: Array<{ name: string; parameters: JsonObject }> = [];
  const reads: SupplierStoreReadInput[] = [];
  let polls = 0;
  const client: AgentRpcClient = {
    rpc(name, parameters) {
      rpcCalls.push({ name, parameters });
      if (name === "assistant_supplier_stock_v1") {
        return Promise.resolve({
          ...envelope(items, tenant),
          ...(extras.otherNames === undefined ? {} : { otherNames: extras.otherNames }),
        });
      }
      if (name === "assistant_record_supplier_store_reading_v1") {
        return Promise.resolve({ recorded: true });
      }
      if (name === "assistant_supplier_browser_readings_v1" && extras.browserReadings) {
        polls++;
        const requestId = parameters.p_request_id as string;
        return Promise.resolve({
          authorityTenantId: extras.browserTenant ?? tenantId,
          items: extras.browserReadings(requestId, polls),
          ...(extras.elsewhere && requestId === extras.elsewhere.requestId
            ? { claimed: extras.elsewhere.claimed(polls) }
            : {}),
        });
      }
      if (name === "assistant_request_supplier_read_v1" && extras.elsewhere) {
        return Promise.resolve({
          authorityTenantId: tenantId,
          requestId: extras.elsewhere.requestId,
        });
      }
      return Promise.reject(new Error(`unexpected ${name}`));
    },
  };
  const reader: SupplierStoreReader = {
    read(input) {
      reads.push(input);
      return Promise.resolve(
        extras.serverReading ?? {
          method: "woocommerce_store_api",
          status: "ok",
          offers: [{
            name: "Motor sellado 68/118",
            sku: "BB118",
            price: 8990,
            currency: "CLP",
            inStock: true,
            quantity: 4,
            url: "https://droppbike.cl/p/bb118/",
          }],
        },
      );
    },
  };
  const executor = createSupabaseAgentToolExecutor(client, {
    supplierStore: reader,
    ...(extras.clock ? { clock: extras.clock } : {}),
  });
  return { executor, rpcCalls, reads };
}

function run(
  executor: ReturnType<typeof setup>["executor"],
  args: JsonObject,
  contextExtras: Partial<AgentToolExecutionContext> = {},
) {
  return executor.execute(
    { id: "c1", name: "check_supplier_stock", arguments: args },
    authority,
    new AbortController().signal,
    {
      runId: "44444444-4444-4444-8444-444444444444",
      providerAttemptNo: 1,
      providerCallHash: "b".repeat(64),
      argumentsHash: "c".repeat(64),
      currentUserMessage: "dime donde lo puedo comprar mas barato, y revisa si tiene stock",
      ...contextExtras,
    },
  );
}

/// Un reloj que avanza sólo cuando alguien espera: las esperas no tardan.
function fakeClock(start = Date.parse("2026-12-13T15:00:00Z")) {
  let now = start;
  const sleeps: number[] = [];
  const clock: AgentToolClock = {
    now: () => now,
    sleep(ms) {
      sleeps.push(ms);
      now += ms;
      return Promise.resolve();
    },
  };
  return { clock, sleeps, start };
}

function fakeBridge(tools: string[] = ["supplier_store_browser"]) {
  const requests: Array<{ id: string; tool: string; input: Record<string, unknown> }> = [];
  const labels: string[] = [];
  const bridge: AgentClientToolBridge = {
    supports: (tool) => tools.includes(tool),
    request(tool, input) {
      const id = `55555555-5555-4555-8555-55555555555${requests.length}`;
      requests.push({ id, tool, input });
      return id;
    },
    status: (label) => labels.push(label),
  };
  return { bridge, requests, labels };
}

const portalSupplier = "33333333-3333-4333-8333-333333333339";

function portalItem(overrides: JsonObject = {}): JsonObject {
  return storeItem({
    entityId: portalSupplier,
    supplierName: "Mayorista con clave",
    website: "https://portal.mayorista-ejemplo.cl/",
    method: "erp_browser",
    detectedAt: new Date(Date.parse("2026-12-13T15:00:00Z") - 2 * 24 * 3_600_000).toISOString(),
    lastStatus: "login_required",
    ...overrides,
  });
}

function browserReading(overrides: JsonObject = {}): JsonObject {
  return {
    entityId: portalSupplier,
    method: "erp_browser",
    browserMethod: "portal_table",
    status: "ok",
    checkedAt: "2026-12-13T15:00:04.000Z",
    offers: [{
      name: "EJE CENTRO SELLADO 68X118",
      sku: "17977",
      price: 5890,
      currency: "CLP",
      inStock: null,
      quantity: null,
      url: null,
      brand: "NECO",
      priceNote: "neto",
      partial: true,
    }],
    ...overrides,
  };
}

Deno.test("the supplier feed answers from the database, with how old the reading is", async () => {
  const readAt = new Date(Date.now() - 12 * 60_000).toISOString();
  const { executor, rpcCalls, reads } = setup([feedItem(readAt)]);
  const execution = await run(executor, { query: "motor sellado 118", suppliers: null });
  assertEquals(execution.succeeded, true);
  assertEquals(rpcCalls[0], {
    name: "assistant_supplier_stock_v1",
    parameters: { p_query: "motor sellado 118", p_supplier_names: null, p_limit: 8 },
  });
  const output = JSON.parse(execution.outputText);
  assertEquals(output.items[0].source, "supplier_feed");
  assertEquals(output.items[0].minutesSinceRead, 12);
  assertEquals(output.items[0].accountDiscountPercent, 5);
  assertEquals(output.items[0].offers[0], {
    name: "Eje de Motor SELLADO VP , 68/118mm",
    brand: "VP Components",
    sku: "E215",
    stock: 1226,
    listNet: 7549,
    offerNet: null,
  });
  // El modelo nunca ve la identidad del proveedor.
  assertEquals(execution.outputText.includes(feedSupplier), false);
  assertEquals(reads.length, 0);
});

Deno.test("never more than 10 answers: the receipt ceiling in the database", async () => {
  const readAt = new Date(Date.now() - 5 * 60_000).toISOString();
  const feeds = Array.from({ length: 7 }, (_, index) => ({
    ...feedItem(readAt),
    entityId: `33333333-3333-4333-8333-3333333334${index}0`,
    supplierName: `Archivo ${index}`,
  }));
  const stores = Array.from({ length: 7 }, (_, index) =>
    storeItem({
      entityId: `33333333-3333-4333-8333-3333333335${index}0`,
      order: `00${index}`,
      supplierName: `Tienda ${index}`,
    }));
  const { executor } = setup([...feeds, ...stores]);
  const execution = await run(executor, { query: "motor sellado 118", suppliers: null });
  assertEquals(execution.succeeded, true);
  assertEquals(execution.result.resultCount, 10);
  assertEquals(JSON.parse(execution.outputText).items.length, 10);
});

Deno.test("with one supplier feed, nine stores fit: every account, not five", async () => {
  // 2026-12-13: «todas las opciones» para cámaras 29 revisó tres proveedores
  // y RBX y Comercial Ciclo, con cuenta del taller, no entraron.
  const readAt = new Date(Date.now() - 5 * 60_000).toISOString();
  const stores = Array.from({ length: 9 }, (_, index) =>
    storeItem({
      entityId: `33333333-3333-4333-8333-3333333336${index}0`,
      order: `00${index}`,
      supplierName: `Tienda ${index}`,
    }));
  const { executor, reads } = setup([feedItem(readAt), ...stores]);
  const execution = await run(executor, { query: "camara 29", suppliers: null });
  assertEquals(execution.result.resultCount, 10);
  assertEquals(reads.length, 9, "every store is read");
});

Deno.test("the model is told to name no one when asked for every option", () => {
  const tool = createDefaultAgentToolRegistry()
    .advertisedFor(authority)
    .find((entry) => entry.name === "check_supplier_stock");
  const description = JSON.stringify(tool ?? null);
  assertEquals(description.includes("todas las opciones"), true);
  assertEquals(description.includes("aunque la conversación ya haya nombrado proveedores"), true);
  assertEquals(description.includes("Un archivo no es todo el catálogo"), true);
  assertEquals(description.includes("otherDevice: none"), true);
  assertEquals(description.includes("readFrom: other_device"), true);
});

Deno.test("a store is read live and the reading is recorded", async () => {
  const { executor, rpcCalls, reads } = setup([storeItem()]);
  const execution = await run(executor, { query: "motor sellado 118", suppliers: ["Droppbike"] });
  assertEquals(reads, [{
    origin: "https://droppbike.cl",
    query: "motor sellado 118",
    knownMethod: null,
  }]);
  const output = JSON.parse(execution.outputText);
  assertEquals(output.items[0].source, "supplier_store");
  assertEquals(output.items[0].readVia, "woocommerce_store_api");
  assertEquals(output.items[0].status, "ok");
  assertEquals(output.items[0].reused, false);
  assertEquals(output.items[0].offers[0].quantity, 4);
  const record = rpcCalls.find((call) =>
    call.name === "assistant_record_supplier_store_reading_v1"
  );
  assertEquals(record?.parameters.p_supplier_id, storeSupplier);
  assertEquals(record?.parameters.p_method, "woocommerce_store_api");
  assertEquals(record?.parameters.p_status, "ok");
  assertEquals(record?.parameters.p_origin, "https://droppbike.cl");
  assertEquals(record?.parameters.p_run_id, "44444444-4444-4444-8444-444444444444");
  assertEquals(rpcCalls[0].parameters.p_supplier_names, ["Droppbike"]);
});

Deno.test("suppliers are asked with the other names the shop gives a part", async () => {
  // 2026-12-14: tres de cinco proveedores «no tenían» cassette 11v; en sus
  // catálogos es «PIÑÓN CASSETTE 11 VEL.».
  const time = fakeClock();
  const link = fakeBridge();
  const { executor, reads } = setup(
    [
      { ...feedItem("2026-12-13T14:50:00.000Z"), searchedAs: "piñón 11v" },
      storeItem(),
      portalItem({ hasAccount: true }),
    ],
    tenantId,
    {
      clock: time.clock,
      otherNames: ["piñón 11v", "freewheel 11v", "corona 11v", 7, " "],
      browserReadings: () => [browserReading()],
    },
  );
  const output = JSON.parse(
    (await run(executor, { query: "cassette 11v", suppliers: null }, {
      clientTools: link.bridge,
      deadlineAt: time.start + 80_000,
    })).outputText,
  );
  const names = ["piñón 11v", "freewheel 11v"];
  assertEquals(output.alsoSearchedAs, names, "the model knows what was already tried");
  assertEquals(output.items[0].searchedAs, "piñón 11v");
  assertEquals(reads.map((input) => input.otherNames), [names]);
  assertEquals(link.requests.map((request) => request.input.otherNames), [names]);

  const plain = setup([storeItem()]);
  const without = JSON.parse(
    (await run(plain.executor, { query: "casco", suppliers: null })).outputText,
  );
  assertEquals(without.alsoSearchedAs, undefined);
  assertEquals(plain.reads[0].otherNames, undefined);
});

Deno.test("a fresh reading of the same search is reused without going out", async () => {
  const checkedAt = new Date(Date.now() - 3 * 60_000).toISOString();
  const { executor, reads } = setup([storeItem({
    method: "woocommerce_store_api",
    recentReading: { method: "woocommerce_store_api", status: "no_matches", offers: [], checkedAt },
  })]);
  const output = JSON.parse(
    (await run(executor, { query: "motor sellado 118", suppliers: null })).outputText,
  );
  assertEquals(reads.length, 0);
  assertEquals(output.items[0].status, "no_matches");
  assertEquals(output.items[0].reused, true);
  assertEquals(output.items[0].checkedAt, checkedAt);
});

Deno.test("a portal with a login is not knocked on every question", async () => {
  const detectedAt = new Date(Date.now() - 2 * 24 * 3_600_000).toISOString();
  const { executor, reads, rpcCalls } = setup([
    storeItem({ method: "erp_browser", detectedAt, lastStatus: "login_required" }),
  ]);
  const output = JSON.parse(
    (await run(executor, { query: "cadena 11v", suppliers: null })).outputText,
  );
  assertEquals(reads.length, 0);
  assertEquals(output.items[0].status, "login_required");
  assertEquals(output.items[0].readVia, "erp_browser");
  assertEquals(
    rpcCalls.some((call) => call.name === "assistant_record_supplier_store_reading_v1"),
    false,
  );
});

Deno.test("a store the server cannot read keeps saying why", async () => {
  const detectedAt = new Date(Date.now() - 3_600_000).toISOString();
  const { executor, reads } = setup([
    storeItem({ method: "erp_browser", detectedAt, lastStatus: "blocked" }),
  ]);
  const output = JSON.parse(
    (await run(executor, { query: "cadena 11v", suppliers: null })).outputText,
  );
  assertEquals(reads.length, 0);
  assertEquals(output.items[0].status, "blocked");
});

Deno.test("a week later the portal is tried again", async () => {
  const detectedAt = new Date(Date.now() - 8 * 24 * 3_600_000).toISOString();
  const { executor, reads } = setup([storeItem({ method: "erp_browser", detectedAt })]);
  await run(executor, { query: "cadena 11v", suppliers: null });
  assertEquals(reads.length, 1);
});

// 2026-12-13: la tienda de un proveedor estaba en mantención a las 00:06 y a las
// 00:26 el asistente dijo «su tienda no publica el catálogo», sin volver a
// intentarlo. Lo habría dicho una semana.
Deno.test("a store that did not answer once is tried again, never called a store without catalog", async () => {
  const failedAt = new Date(Date.now() - 20 * 60_000).toISOString();
  const { executor, reads } = setup([
    storeItem({
      method: "none",
      detectedAt: failedAt,
      lastStatus: "unreachable",
      lastFailureAt: failedAt,
      consecutiveFailures: 1,
    }),
  ]);
  const output = JSON.parse(
    (await run(executor, { query: "motor sellado 118", suppliers: null })).outputText,
  );
  assertEquals(reads.length, 1);
  assertEquals(output.items[0].status, "ok");
  assertEquals(output.items[0].reused, false);
});

Deno.test("three failures in a row rest a few hours, still saying it did not answer", async () => {
  const failedAt = new Date(Date.now() - 30 * 60_000).toISOString();
  const { executor, reads, rpcCalls } = setup([
    storeItem({
      method: "none",
      detectedAt: new Date(Date.now() - 3 * 3_600_000).toISOString(),
      lastStatus: "unreachable",
      lastFailureAt: failedAt,
      consecutiveFailures: 3,
    }),
  ]);
  const output = JSON.parse(
    (await run(executor, { query: "motor sellado 118", suppliers: null })).outputText,
  );
  assertEquals(reads.length, 0);
  assertEquals(output.items[0].status, "unreachable");
  assertEquals(output.items[0].readVia, "none");
  assertEquals(output.items[0].reused, true);
  assertEquals(output.items[0].checkedAt, failedAt);
  assertEquals(
    rpcCalls.some((call) => call.name === "assistant_record_supplier_store_reading_v1"),
    false,
  );

  const longAgo = new Date(Date.now() - 7 * 3_600_000).toISOString();
  const rested = setup([
    storeItem({
      method: "none",
      detectedAt: longAgo,
      lastStatus: "unreachable",
      lastFailureAt: longAgo,
      consecutiveFailures: 3,
    }),
  ]);
  await run(rested.executor, { query: "motor sellado 118", suppliers: null });
  assertEquals(rested.reads.length, 1, "after the rest it is tried again");
});

Deno.test("a supplier without a website is said, not fetched", async () => {
  // Sin sitio en la ficha se dice eso, no que su tienda no tenga una conexión
  // legible (2026-12-13: Vittal, que trae Kenda, no tiene tienda en línea).
  const { executor, reads } = setup([storeItem({ website: null })]);
  const output = JSON.parse(
    (await run(executor, { query: "cadena 11v", suppliers: null })).outputText,
  );
  assertEquals(reads.length, 0);
  assertEquals(output.items[0].status, "no_website");
});

Deno.test("a website that cannot be opened is still «no connection»", async () => {
  const { executor, reads } = setup([storeItem({ website: "ftp://catalogo" })]);
  const output = JSON.parse(
    (await run(executor, { query: "cadena 11v", suppliers: null })).outputText,
  );
  assertEquals(reads.length, 0);
  assertEquals(output.items[0].status, "no_public_catalog");
});

Deno.test("bad arguments and another taller's answer are refused", async () => {
  const { executor } = setup([]);
  assertEquals((await run(executor, { query: "x", suppliers: null })).succeeded, false);
  assertEquals((await run(executor, { query: "cadena", suppliers: [] })).succeeded, false);
  assertEquals(
    (await run(executor, { query: "cadena", suppliers: null, extra: 1 })).succeeded,
    false,
  );
  const foreign = setup(
    [feedItem(new Date().toISOString())],
    "99999999-9999-4999-8999-999999999999",
  );
  const execution = await run(foreign.executor, { query: "cadena", suppliers: null });
  assertEquals(execution.succeeded, false);
  assertEquals(execution.result.items.length, 0);
});

Deno.test("the tool is offered only to whoever can read purchases", () => {
  const registry = createDefaultAgentToolRegistry();
  const names = (capabilities: AgentCapability[]) =>
    registry.advertisedFor({ ...authority, capabilities }).map((tool) => tool.name);
  assertEquals(
    names(["ai.read.operational", "ai.read.purchases"]).includes("check_supplier_stock"),
    true,
  );
  assertEquals(names(["ai.read.operational"]).includes("check_supplier_stock"), false);
  // `suppliers` puede omitirse: es null por defecto.
  registry.validateProviderCalls(
    [{ id: "1", name: "check_supplier_stock", arguments: { query: "motor sellado 118" } }],
    authority,
  );
});

// ---------------------------------------------------------------------------
// El navegador del ERP (2026-12-13): lo que el servidor no puede leer —un
// portal con clave, una tienda protegida o una que sólo contesta desde
// Chile— lo lee la app de quien pregunta, mientras se escribe la respuesta.

Deno.test("a portal with a login is read by the ERP browser while the answer is written", async () => {
  const time = fakeClock();
  const link = fakeBridge();
  const { executor, reads, rpcCalls } = setup(
    [portalItem({ browserMethod: "portal_table" })],
    tenantId,
    {
      clock: time.clock,
      // La primera consulta todavía no trae nada; la segunda, la lectura.
      browserReadings: (_id, poll) => poll >= 2 ? [browserReading()] : [],
    },
  );
  const output = JSON.parse(
    (await run(executor, { query: "motor sellado 118", suppliers: null }, {
      clientTools: link.bridge,
      deadlineAt: time.start + 80_000,
    })).outputText,
  );
  assertEquals(reads.length, 0, "the server does not knock on a portal it cannot read");
  assertEquals(link.requests, [{
    id: "55555555-5555-4555-8555-555555555550",
    tool: "supplier_store_browser",
    input: {
      query: "motor sellado 118",
      // 40 s de espera como máximo, menos el margen para que la app anote.
      budgetMs: 37_500,
      stores: [{
        supplierId: portalSupplier,
        supplierName: "Mayorista con clave",
        origin: "https://portal.mayorista-ejemplo.cl",
        browserMethod: "portal_table",
        hasAccount: false,
        signIn: false,
      }],
    },
  }]);
  assertEquals(link.labels, ["Revisando Mayorista con clave en el navegador del ERP…"]);
  assertEquals(time.sleeps, [1_500, 900], "it asks again shortly, never in a tight loop");
  assertEquals(output.items[0], {
    supplierName: "Mayorista con clave",
    source: "supplier_store",
    readVia: "erp_browser",
    status: "ok",
    checkedAt: "2026-12-13T15:00:04.000Z",
    reused: false,
    offers: [{
      name: "EJE CENTRO SELLADO 68X118",
      sku: "17977",
      price: 5890,
      currency: "CLP",
      inStock: null,
      quantity: null,
      url: null,
      brand: "NECO",
      priceNote: "neto",
      partial: true,
    }],
  });
  assertEquals(
    rpcCalls.some((call) => call.name === "assistant_record_supplier_store_reading_v1"),
    false,
    "the app records what it read; the server records nothing for it",
  );
  assertEquals(
    rpcCalls.filter((call) => call.name === "assistant_supplier_browser_readings_v1")
      .map((call) => call.parameters),
    [
      { p_request_id: "55555555-5555-4555-8555-555555555550" },
      { p_request_id: "55555555-5555-4555-8555-555555555550" },
    ],
  );
});

Deno.test("what the server could not read goes to the browser in the same answer", async () => {
  const time = fakeClock();
  const link = fakeBridge();
  const { executor, reads, rpcCalls } = setup(
    [storeItem({ entityId: portalSupplier, supplierName: "Tienda protegida" })],
    tenantId,
    {
      clock: time.clock,
      serverReading: { method: "erp_browser", status: "blocked", offers: [] },
      browserReadings: () => [browserReading({ browserMethod: "page_cards" })],
    },
  );
  const output = JSON.parse(
    (await run(executor, { query: "motor sellado 118", suppliers: null }, {
      clientTools: link.bridge,
      deadlineAt: time.start + 80_000,
    })).outputText,
  );
  assertEquals(reads.length, 1, "the server tries first: it had never seen this store");
  assertEquals(
    rpcCalls.find((call) => call.name === "assistant_record_supplier_store_reading_v1")
      ?.parameters.p_status,
    "blocked",
    "and what it found is remembered, so next time it goes straight to the browser",
  );
  assertEquals(link.requests.length, 1);
  assertEquals(output.items[0].readVia, "erp_browser");
  assertEquals(output.items[0].status, "ok");
});

Deno.test("a store that never answered the server goes straight to the browser", async () => {
  const time = fakeClock();
  const link = fakeBridge();
  const failedAt = new Date(time.start - 20 * 60_000).toISOString();
  const { executor, reads } = setup(
    [storeItem({
      entityId: portalSupplier,
      supplierName: "Sólo desde Chile",
      method: "none",
      detectedAt: failedAt,
      lastStatus: "unreachable",
      lastFailureAt: failedAt,
      consecutiveFailures: 2,
    })],
    tenantId,
    {
      clock: time.clock,
      browserReadings: () => [
        browserReading({ status: "no_matches", offers: [], readerVersion: "1.3.0" }),
      ],
    },
  );
  const output = JSON.parse(
    (await run(executor, { query: "motor sellado 118", suppliers: null }, {
      clientTools: link.bridge,
      deadlineAt: time.start + 80_000,
    })).outputText,
  );
  assertEquals(
    reads.length,
    0,
    "waiting again for the server's timeout would eat the answer's time",
  );
  assertEquals(output.items[0].status, "no_matches");
  assertEquals(output.items[0].readVia, "erp_browser");
});

Deno.test("a public store that failed once is still the server's to retry", async () => {
  const time = fakeClock();
  const link = fakeBridge();
  const failedAt = new Date(time.start - 20 * 60_000).toISOString();
  const { executor, reads } = setup(
    [storeItem({
      method: "woocommerce_store_api",
      detectedAt: failedAt,
      lastStatus: "unreachable",
      lastFailureAt: failedAt,
      consecutiveFailures: 1,
    })],
    tenantId,
    { clock: time.clock },
  );
  const output = JSON.parse(
    (await run(executor, { query: "motor sellado 118", suppliers: null }, {
      clientTools: link.bridge,
      deadlineAt: time.start + 80_000,
    })).outputText,
  );
  assertEquals(reads.length, 1);
  assertEquals(link.requests.length, 0);
  assertEquals(output.items[0].readVia, "woocommerce_store_api");
});

Deno.test("a reading that does not arrive in time is said as still being read, never as no stock", async () => {
  const time = fakeClock();
  const link = fakeBridge();
  const { executor, rpcCalls } = setup([portalItem()], tenantId, {
    clock: time.clock,
    browserReadings: () => [],
  });
  const execution = await run(executor, { query: "motor sellado 118", suppliers: null }, {
    clientTools: link.bridge,
    deadlineAt: time.start + 80_000,
  });
  const output = JSON.parse(execution.outputText);
  assertEquals(execution.succeeded, true);
  assertEquals(output.items[0].status, "reading");
  assertEquals(output.items[0].readVia, "erp_browser");
  assertEquals(output.items[0].offers, []);
  assertEquals(
    time.sleeps.reduce((total, ms) => total + ms, 0),
    40_000,
    "it waits its whole allowance and not a millisecond more",
  );
  const polls = rpcCalls.filter((call) => call.name === "assistant_supplier_browser_readings_v1");
  assertEquals(polls.length <= 45, true, `${polls.length} polls`);
});

Deno.test("the wait leaves time to write the answer", async () => {
  const time = fakeClock();
  const link = fakeBridge();
  const { executor } = setup([portalItem()], tenantId, {
    clock: time.clock,
    browserReadings: () => [],
  });
  // Quedan 50 s de respuesta: 30 son para escribirla, 20 para el navegador.
  await run(executor, { query: "motor sellado 118", suppliers: null }, {
    clientTools: link.bridge,
    deadlineAt: time.start + 50_000,
  });
  assertEquals(link.requests[0].input.budgetMs, 17_500);
  assertEquals(time.sleeps.reduce((total, ms) => total + ms, 0), 20_000);

  // Con menos de 8 s para el navegador no se le pide nada: se dice dónde se lee.
  const late = fakeBridge();
  const short = setup([portalItem()], tenantId, { clock: fakeClock().clock });
  const output = JSON.parse(
    (await run(short.executor, { query: "motor sellado 118", suppliers: null }, {
      clientTools: late.bridge,
      deadlineAt: time.start + 35_000,
    })).outputText,
  );
  assertEquals(late.requests.length, 0);
  assertEquals(output.items[0].status, "login_required");
  assertEquals(output.items[0].browser, "no_time_left");
});

Deno.test("a store the browser could not read three times rests, saying what it last found", async () => {
  const time = fakeClock();
  const link = fakeBridge();
  const failedAt = new Date(time.start - 30 * 60_000).toISOString();
  const resting = portalItem({
    lastStatus: "no_public_catalog",
    browserLastStatus: "unreadable",
    browserLastFailureAt: failedAt,
    browserConsecutiveFailures: 3,
  });
  const { executor, reads } = setup([resting], tenantId, { clock: time.clock });
  const output = JSON.parse(
    (await run(executor, { query: "motor sellado 118", suppliers: null }, {
      clientTools: link.bridge,
      deadlineAt: time.start + 80_000,
    })).outputText,
  );
  assertEquals(link.requests.length, 0, "no browser is opened to find the same thing");
  assertEquals(reads.length, 0);
  assertEquals(output.items[0].status, "unreadable");
  assertEquals(output.items[0].readVia, "erp_browser");
  assertEquals(output.items[0].reused, true);
  assertEquals(output.items[0].checkedAt, failedAt);

  // Un ingreso pendiente no descansa: la persona puede entrar cuando quiera.
  const waiting = fakeBridge();
  const login = setup(
    [portalItem({
      browserLastStatus: "login_required",
      browserLastFailureAt: failedAt,
      browserConsecutiveFailures: 9,
    })],
    tenantId,
    { clock: fakeClock().clock, browserReadings: () => [browserReading()] },
  );
  await run(login.executor, { query: "motor sellado 118", suppliers: null }, {
    clientTools: waiting.bridge,
    deadlineAt: time.start + 80_000,
  });
  assertEquals(waiting.requests.length, 1);

  // Pasadas las horas de descanso se vuelve a intentar.
  const again = fakeBridge();
  const later = setup(
    [portalItem({
      lastStatus: "no_public_catalog",
      browserLastStatus: "unreadable",
      browserLastFailureAt: new Date(time.start - 7 * 3_600_000).toISOString(),
      browserConsecutiveFailures: 3,
    })],
    tenantId,
    { clock: fakeClock().clock, browserReadings: () => [browserReading()] },
  );
  await run(later.executor, { query: "motor sellado 118", suppliers: null }, {
    clientTools: again.bridge,
    deadlineAt: time.start + 80_000,
  });
  assertEquals(again.requests.length, 1);
});

const otherRequest = "66666666-6666-4666-8666-666666666666";
const unreachableReading = () =>
  browserReading({ status: "unreachable", browserMethod: null, offers: [] });

Deno.test("only public aliases reach the server and browser, even if a portal is unreachable", async () => {
  const time = fakeClock();
  const link = fakeBridge();
  const searchPrivacy = new SearchPrivacy();
  searchPrivacy.remember("search_customers", [{ name: "Persona Sintética" }]);
  const { executor, reads, rpcCalls } = setup([storeItem(), portalItem()], tenantId, {
    clock: time.clock,
    otherNames: ["cadena Persona Sintética", "cadena OC-1234", "CN-HG601", "cadena 11v"],
    browserReadings: () => [unreachableReading()],
    elsewhere: { requestId: otherRequest, claimed: () => true },
  });
  const execution = await run(executor, { query: "cadena 11 velocidades", suppliers: null }, {
    clientTools: link.bridge,
    deadlineAt: time.start + 80_000,
    searchPrivacy,
  });
  const names = ["CN-HG601", "cadena 11v"];
  assertEquals(reads.map((input) => input.otherNames), [names]);
  assertEquals(link.requests.map((request) => request.input.otherNames), [names]);
  assertEquals(JSON.parse(execution.outputText).alsoSearchedAs, names);
  // Al tomar un pedido otro equipo vuelve a generar los nombres desde la base.
  assertEquals(rpcCalls.some((call) => call.name === "assistant_request_supplier_read_v1"), false);
});

Deno.test("a site out of reach from here is read by another open device of the shop", async () => {
  // 2026-12-14: Comercial Ciclo sólo contesta desde Chile y el dueño pregunta
  // desde fuera; el ERP del taller está abierto allá día y noche.
  const time = fakeClock();
  const link = fakeBridge();
  const { executor, rpcCalls } = setup([portalItem({ hasAccount: true })], tenantId, {
    clock: time.clock,
    elsewhere: { requestId: otherRequest, claimed: () => true },
    browserReadings: (requestId, poll) =>
      requestId !== otherRequest
        ? [unreachableReading()]
        : poll >= 5
        ? [browserReading({ accountSession: "signed_in" })]
        : [],
  });
  const output = JSON.parse(
    (await run(executor, { query: "camara 29", suppliers: null }, {
      clientTools: link.bridge,
      deadlineAt: time.start + 80_000,
    })).outputText,
  );
  assertEquals(
    rpcCalls.filter((call) => call.name === "assistant_request_supplier_read_v1")
      .map((call) => call.parameters),
    [{
      p_supplier_id: portalSupplier,
      p_query: "camara 29",
      p_run_id: "44444444-4444-4444-8444-444444444444",
    }],
    "asked once, by supplier: never by address",
  );
  assertEquals(output.items[0].status, "ok");
  assertEquals(output.items[0].readFrom, "other_device");
  assertEquals(output.items[0].account, "signed_in");
  assertEquals(output.items[0].offers.length, 1);
  assertEquals(output.items[0].otherDevice, undefined);
  assertEquals(link.labels, [
    "Revisando Mayorista con clave en el navegador del ERP…",
    "Leyendo Mayorista con clave desde otro equipo…",
  ]);
});

Deno.test("when no other device takes it, the answer says so without using up the time", async () => {
  const time = fakeClock();
  const { executor } = setup([portalItem()], tenantId, {
    clock: time.clock,
    elsewhere: { requestId: otherRequest, claimed: () => false },
    browserReadings: (requestId) => requestId === otherRequest ? [] : [unreachableReading()],
  });
  const output = JSON.parse(
    (await run(executor, { query: "camara 29", suppliers: null }, {
      clientTools: fakeBridge().bridge,
      deadlineAt: time.start + 80_000,
    })).outputText,
  );
  assertEquals(output.items[0].status, "unreachable");
  assertEquals(output.items[0].otherDevice, "none");
  const waited = time.clock.now() - time.start;
  assertEquals(waited >= 9_000 && waited < 14_000, true, `waited ${waited} ms`);
});

Deno.test("what another device took and has not finished is told with what this one saw", async () => {
  const time = fakeClock();
  const { executor } = setup([portalItem()], tenantId, {
    clock: time.clock,
    elsewhere: { requestId: otherRequest, claimed: () => true },
    browserReadings: (requestId) => requestId === otherRequest ? [] : [unreachableReading()],
  });
  const output = JSON.parse(
    (await run(executor, { query: "camara 29", suppliers: null }, {
      clientTools: fakeBridge().bridge,
      deadlineAt: time.start + 80_000,
    })).outputText,
  );
  // Una tienda caída tampoco le contestó al otro equipo: decir sólo «se está
  // leyendo» escondía que desde aquí no abrió.
  assertEquals(output.items[0].status, "unreachable");
  assertEquals(output.items[0].otherDevice, "reading");
});

Deno.test("a site that answers with its own error is down for everyone", async () => {
  const time = fakeClock();
  const { executor, rpcCalls } = setup([portalItem()], tenantId, {
    clock: time.clock,
    elsewhere: { requestId: otherRequest, claimed: () => true },
    browserReadings: () => [
      browserReading({ status: "site_down", browserMethod: null, offers: [] }),
    ],
  });
  const output = JSON.parse(
    (await run(executor, { query: "camara 29", suppliers: null }, {
      clientTools: fakeBridge().bridge,
      deadlineAt: time.start + 80_000,
    })).outputText,
  );
  assertEquals(output.items[0].status, "site_down");
  assertEquals(output.items[0].otherDevice, undefined);
  assertEquals(
    rpcCalls.some((call) => call.name === "assistant_request_supplier_read_v1"),
    false,
    "another device would get the same error",
  );
});

Deno.test("«it has none» counts only from a reader that checks it", async () => {
  // 2026-12-14: el computador del taller corría la versión anterior del ERP y
  // el asistente dijo que el proveedor «no tiene cámaras 29». Tiene siete.
  const said = async (readerVersion: string | null, recent: boolean, otherNames?: string[]) => {
    const time = fakeClock();
    const reading = browserReading({
      status: "no_matches",
      browserMethod: "page_cards",
      offers: [],
      accountSession: "signed_in",
      readerVersion,
    });
    const { executor } = setup(
      [portalItem({
        hasAccount: true,
        recentReading: recent ? { ...reading, readBy: "erp_browser" } : null,
      })],
      tenantId,
      { clock: time.clock, otherNames, browserReadings: () => [reading] },
    );
    const output = JSON.parse(
      (await run(executor, { query: "camara 29", suppliers: null }, {
        clientTools: fakeBridge().bridge,
        deadlineAt: time.start + 80_000,
      })).outputText,
    );
    assertEquals(output.items[0].reused, recent);
    return output.items[0].status;
  };
  for (const recent of [false, true]) {
    assertEquals(await said(null, recent), "not_confirmed");
    assertEquals(await said("1.2.9", recent), "not_confirmed");
    assertEquals(await said("1.3.0", recent), "no_matches");
    assertEquals(await said("1.10.0", recent), "no_matches");
    assertEquals(await said("2.0.0", recent), "no_matches");
    // Con otros nombres que preguntar, vale el de un lector que los usa.
    assertEquals(await said("1.3.0", recent, ["piñón 29"]), "not_confirmed");
    assertEquals(await said("1.4.0", recent, ["piñón 29"]), "no_matches");
  }
});

Deno.test("another device is asked only when the site is out of reach, and only if the base agrees", async () => {
  const time = fakeClock();
  const asked = setup([portalItem()], tenantId, {
    clock: time.clock,
    elsewhere: { requestId: otherRequest, claimed: () => true },
    browserReadings: () => [
      browserReading({ status: "login_required", browserMethod: null, offers: [] }),
    ],
  });
  await run(asked.executor, { query: "camara 29", suppliers: null }, {
    clientTools: fakeBridge().bridge,
    deadlineAt: time.start + 80_000,
  });
  assertEquals(
    asked.rpcCalls.some((call) => call.name === "assistant_request_supplier_read_v1"),
    false,
    "a site that answered is not another device's business",
  );

  const refused = fakeClock();
  const { executor } = setup([portalItem()], tenantId, {
    clock: refused.clock,
    elsewhere: { requestId: null, claimed: () => false },
    browserReadings: () => [unreachableReading()],
  });
  const output = JSON.parse(
    (await run(executor, { query: "camara 29", suppliers: null }, {
      clientTools: fakeBridge().bridge,
      deadlineAt: refused.start + 80_000,
    })).outputText,
  );
  assertEquals(output.items[0].status, "unreachable");
  assertEquals(refused.clock.now() - refused.start, 1_500, "nothing else to wait for");
});

Deno.test("a site out of reach from here does not rest: the other device may reach it", async () => {
  const time = fakeClock();
  const link = fakeBridge();
  const { executor } = setup(
    [portalItem({
      browserLastStatus: "unreachable",
      browserLastFailureAt: new Date(time.start - 60_000).toISOString(),
      browserConsecutiveFailures: 9,
    })],
    tenantId,
    { clock: time.clock, browserReadings: () => [browserReading()] },
  );
  await run(executor, { query: "camara 29", suppliers: null }, {
    clientTools: link.bridge,
    deadlineAt: time.start + 80_000,
  });
  assertEquals(link.requests.length, 1);
});

Deno.test("from a device without the ERP browser the answer says where that supplier is read", async () => {
  const { executor, reads } = setup(
    [
      portalItem({ lastStatus: "unreachable", browserMethod: "page_cards" }),
    ],
    tenantId,
    { clock: fakeClock().clock },
  );
  const output = JSON.parse(
    (await run(executor, { query: "motor sellado 118", suppliers: null })).outputText,
  );
  assertEquals(reads.length, 0, "the browser read it last time: the server still cannot");
  assertEquals(output.items[0].readVia, "erp_browser");
  assertEquals(output.items[0].status, "no_public_catalog");
  assertEquals(output.items[0].browser, "not_on_this_device");
});

Deno.test("what the browser could not do is told as it is", async () => {
  const time = fakeClock();
  const link = fakeBridge();
  const { executor } = setup([portalItem()], tenantId, {
    clock: time.clock,
    browserReadings: () => [
      browserReading({ status: "login_required", browserMethod: null, offers: [] }),
    ],
  });
  const output = JSON.parse(
    (await run(executor, { query: "motor sellado 118", suppliers: null }, {
      clientTools: link.bridge,
      deadlineAt: time.start + 80_000,
    })).outputText,
  );
  assertEquals(output.items[0].status, "login_required");
  assertEquals(output.items[0].reused, false);
  assertEquals(output.items[0].browser, undefined);
});

Deno.test("another taller's browser readings are never used", async () => {
  const time = fakeClock();
  const link = fakeBridge();
  const { executor } = setup([portalItem()], tenantId, {
    clock: time.clock,
    browserTenant: "99999999-9999-4999-8999-999999999999",
    browserReadings: () => [browserReading()],
  });
  const output = JSON.parse(
    (await run(executor, { query: "motor sellado 118", suppliers: null }, {
      clientTools: link.bridge,
      deadlineAt: time.start + 80_000,
    })).outputText,
  );
  assertEquals(output.items[0].status, "reading");
  assertEquals(output.items[0].offers, []);
});

Deno.test("an app that cannot read portals is never asked to", async () => {
  const link = fakeBridge(["otra_cosa"]);
  const time = fakeClock();
  const { executor } = setup([portalItem()], tenantId, { clock: time.clock });
  const output = JSON.parse(
    (await run(executor, { query: "motor sellado 118", suppliers: null }, {
      clientTools: link.bridge,
      deadlineAt: time.start + 80_000,
    })).outputText,
  );
  assertEquals(link.requests.length, 0);
  assertEquals(output.items[0].browser, "not_on_this_device");
});

// ── La cuenta del taller: el precio dice de quién es (2026-12-13) ──────────
//
// El dueño preguntó por un proveedor donde el taller compra con cuenta y la
// respuesta mostró los precios públicos de la tienda sin decirlo.

const accountApp = ["supplier_store_browser", "supplier_account_session"];

Deno.test("where the taller has an account, a price the server read is told as public", async () => {
  const { executor, reads } = setup([
    storeItem({ hasAccount: true, accountSignInMayBeTried: true }),
  ]);
  const output = JSON.parse(
    (await run(executor, { query: "motor sellado 118", suppliers: ["Droppbike"] })).outputText,
  );
  assertEquals(reads.length, 1, "from the web there is only the server to read it");
  assertEquals(output.items[0].status, "ok");
  assertEquals(output.items[0].account, "signed_out");
});

Deno.test("without an account there is nothing to warn about", async () => {
  const { executor } = setup([storeItem({ hasAccount: false })]);
  const output = JSON.parse(
    (await run(executor, { query: "motor sellado 118", suppliers: ["Droppbike"] })).outputText,
  );
  assertEquals("account" in output.items[0], false);
});

Deno.test("an app that signs in reads the account supplier itself, public connection or not", async () => {
  const time = fakeClock();
  const link = fakeBridge(accountApp);
  const { executor, reads } = setup(
    [storeItem({
      method: "woocommerce_store_api",
      detectedAt: new Date(time.start - 3_600_000).toISOString(),
      hasAccount: true,
      accountSignInMayBeTried: true,
    })],
    tenantId,
    {
      clock: time.clock,
      browserReadings: () => [browserReading({
        entityId: storeSupplier,
        browserMethod: "woocommerce_store_api",
        accountSession: "signed_in",
      })],
    },
  );
  const output = JSON.parse(
    (await run(executor, { query: "motor sellado 118", suppliers: null }, {
      clientTools: link.bridge,
      deadlineAt: time.start + 80_000,
    })).outputText,
  );
  assertEquals(reads.length, 0, "the server only sees the public price");
  assertEquals(
    (link.requests[0].input.stores as JsonObject[])[0],
    {
      supplierId: storeSupplier,
      supplierName: "Droppbike",
      origin: "https://droppbike.cl",
      browserMethod: null,
      hasAccount: true,
      signIn: true,
    },
  );
  assertEquals(output.items[0].readVia, "erp_browser");
  assertEquals(output.items[0].account, "signed_in");
});

Deno.test("six account stores go to the app in requests of five, read at the same time", async () => {
  // 2026-12-13: con la tienda de MKR, seis tiendas con cuenta fueron en un
  // solo pedido. La app acepta cinco y descartó el pedido entero: ninguna se
  // leyó y el asistente esperó 40 s para decir «se está leyendo».
  const time = fakeClock();
  const link = fakeBridge(accountApp);
  const stores = Array.from({ length: 6 }, (_, index) =>
    storeItem({
      entityId: `33333333-3333-4333-8333-3333333337${index}0`,
      order: `00${index}`,
      supplierName: `Mayorista ${index}`,
      website: `https://mayorista${index}.ejemplo.cl/`,
      method: "woocommerce_store_api",
      detectedAt: new Date(time.start - 3_600_000).toISOString(),
      hasAccount: true,
      accountSignInMayBeTried: true,
    }));
  const { executor, reads, rpcCalls } = setup(stores, tenantId, {
    clock: time.clock,
    // La app anota cada pedido por su id, con lo que ese pedido traía.
    browserReadings: (requestId) =>
      link.requests
        .filter((request) => request.id === requestId)
        .flatMap((request) =>
          (request.input.stores as JsonObject[]).map((store) =>
            browserReading({ entityId: store.supplierId as string, accountSession: "signed_in" })
          )
        ),
  });
  const output = JSON.parse(
    (await run(executor, { query: "camara 29", suppliers: null }, {
      clientTools: link.bridge,
      deadlineAt: time.start + 80_000,
    })).outputText,
  );
  assertEquals(reads.length, 0, "account stores are read by the app");
  assertEquals(
    link.requests.map((request) => (request.input.stores as JsonObject[]).length),
    [5, 1],
  );
  assertEquals(
    link.requests.map((request) => request.input.budgetMs),
    [37_500, 37_500],
    "both requests go out at once, with the same time to read",
  );
  assertEquals(link.labels.length, 1, "one status line for the whole reading");
  assertEquals(output.items.length, 6);
  assertEquals(
    output.items.map((item: JsonObject) => [item.supplierName, item.status, item.account]),
    stores.map((store) => [store.supplierName, "ok", "signed_in"]),
  );
  assertEquals(
    new Set(
      rpcCalls.filter((call) => call.name === "assistant_supplier_browser_readings_v1")
        .map((call) => call.parameters.p_request_id),
    ).size,
    2,
    "it waits for both requests",
  );
});

Deno.test("an older app reads as before and nobody knows which prices it saw", async () => {
  const time = fakeClock();
  const link = fakeBridge();
  const { executor, reads } = setup(
    [
      storeItem({
        method: "woocommerce_store_api",
        detectedAt: new Date(time.start - 3_600_000).toISOString(),
        hasAccount: true,
        accountSignInMayBeTried: true,
      }),
      portalItem({ hasAccount: true, accountSignInMayBeTried: true }),
    ],
    tenantId,
    {
      clock: time.clock,
      browserReadings: () => [browserReading({ browserMethod: "page_cards" })],
    },
  );
  const output = JSON.parse(
    (await run(executor, { query: "motor sellado 118", suppliers: null }, {
      clientTools: link.bridge,
      deadlineAt: time.start + 80_000,
    })).outputText,
  );
  assertEquals(reads.length, 1, "the public connection is still the server's");
  assertEquals(output.items[0].account, "signed_out");
  assertEquals(output.items[1].readVia, "erp_browser");
  assertEquals(output.items[1].account, "unknown", "cards may be public or the account's");
});

Deno.test("a portal table is only seen with the session open", async () => {
  const time = fakeClock();
  const link = fakeBridge();
  const { executor } = setup(
    [portalItem({ hasAccount: true, accountSignInMayBeTried: true })],
    tenantId,
    { clock: time.clock, browserReadings: () => [browserReading()] },
  );
  const output = JSON.parse(
    (await run(executor, { query: "motor sellado 118", suppliers: null }, {
      clientTools: link.bridge,
      deadlineAt: time.start + 80_000,
    })).outputText,
  );
  assertEquals(output.items[0].account, "signed_in");
});

Deno.test("a sign-in that failed is said and is not tried again on every question", async () => {
  const time = fakeClock();
  const link = fakeBridge(accountApp);
  const { executor } = setup(
    [portalItem({
      hasAccount: true,
      accountSignInMayBeTried: false,
      accountSignInFailedAt: new Date(time.start - 20 * 60_000).toISOString(),
    })],
    tenantId,
    {
      clock: time.clock,
      browserReadings: () => [browserReading({
        browserMethod: "page_cards",
        accountSession: "signed_out",
      })],
    },
  );
  const output = JSON.parse(
    (await run(executor, { query: "motor sellado 118", suppliers: null }, {
      clientTools: link.bridge,
      deadlineAt: time.start + 80_000,
    })).outputText,
  );
  assertEquals((link.requests[0].input.stores as JsonObject[])[0].signIn, false);
  assertEquals(output.items[0].account, "sign_in_failed");
});

Deno.test("with the account app, what the server read a minute ago is not the account's price", async () => {
  const time = fakeClock();
  const recent = {
    method: "woocommerce_store_api",
    browserMethod: null,
    readBy: "server",
    accountSession: null,
    status: "ok",
    offers: [{ name: "Motor sellado 68/118", price: 8990 }],
    checkedAt: new Date(time.start - 60_000).toISOString(),
  };
  const item = storeItem({
    method: "woocommerce_store_api",
    detectedAt: new Date(time.start - 3_600_000).toISOString(),
    hasAccount: true,
    accountSignInMayBeTried: true,
    recentReading: recent,
  });

  const link = fakeBridge(accountApp);
  const withApp = setup([item], tenantId, {
    clock: time.clock,
    browserReadings: () => [browserReading({
      entityId: storeSupplier,
      browserMethod: "woocommerce_store_api",
      accountSession: "signed_in",
    })],
  });
  const fromApp = JSON.parse(
    (await run(withApp.executor, { query: "motor sellado 118", suppliers: null }, {
      clientTools: link.bridge,
      deadlineAt: time.start + 80_000,
    })).outputText,
  );
  assertEquals(link.requests.length, 1, "the app is asked for the account's price");
  assertEquals(fromApp.items[0].account, "signed_in");

  const fromWeb = JSON.parse(
    (await run(setup([item]).executor, { query: "motor sellado 118", suppliers: null }))
      .outputText,
  );
  assertEquals(fromWeb.items[0].reused, true);
  assertEquals(fromWeb.items[0].account, "signed_out", "reused, and still said as public");
});

Deno.test("a reading without prices only carries the account when the sign-in failed", async () => {
  const time = fakeClock();
  const read = async (accountSession: string) => {
    const link = fakeBridge(accountApp);
    const { executor } = setup(
      [portalItem({ hasAccount: true, accountSignInMayBeTried: true })],
      tenantId,
      {
        clock: time.clock,
        browserReadings: () => [browserReading({
          browserMethod: null,
          status: "login_required",
          offers: [],
          accountSession,
        })],
      },
    );
    return JSON.parse(
      (await run(executor, { query: "motor sellado 118", suppliers: null }, {
        clientTools: link.bridge,
        deadlineAt: time.start + 80_000,
      })).outputText,
    ).items[0];
  };
  const failed = await read("sign_in_failed");
  assertEquals([failed.status, failed.account], ["login_required", "sign_in_failed"]);
  const waiting = await read("signed_out");
  assertEquals(waiting.status, "login_required");
  assertEquals("account" in waiting, false, "login_required already says it");
});

Deno.test("a session the app invents is not repeated to the model", async () => {
  const time = fakeClock();
  const link = fakeBridge(accountApp);
  const { executor } = setup(
    [portalItem({ hasAccount: true, accountSignInMayBeTried: true })],
    tenantId,
    {
      clock: time.clock,
      browserReadings: () => [browserReading({
        browserMethod: "page_cards",
        accountSession: "half_signed",
      })],
    },
  );
  const output = JSON.parse(
    (await run(executor, { query: "motor sellado 118", suppliers: null }, {
      clientTools: link.bridge,
      deadlineAt: time.start + 80_000,
    })).outputText,
  );
  assertEquals(output.items[0].account, "unknown");
});

// Lo medido de un proveedor que no vende en línea, o que es un mercado
// (2026-12-13). Antes el asistente decía de ellos «no contestó» o «no se pudo
// leer».
Deno.test("a supplier measured as quoting only is said so, without opening its site", async () => {
  const time = fakeClock();
  const link = fakeBridge();
  const { executor, reads } = setup(
    [storeItem({
      supplierName: "Distribuidor que cotiza",
      catalogNote: "quote_only",
      catalogNoteAt: new Date(time.start - 2 * 24 * 60 * 60 * 1000).toISOString(),
    })],
    tenantId,
    { clock: time.clock },
  );
  const output = JSON.parse(
    (await run(executor, { query: "neumatico 29", suppliers: null }, {
      clientTools: link.bridge,
      deadlineAt: time.start + 80_000,
    })).outputText,
  );
  assertEquals(reads.length, 0, "the server does not read it");
  assertEquals(link.requests.length, 0, "nor does the browser");
  assertEquals(output.items[0].status, "no_public_catalog");
  assertEquals(output.items[0].catalogNote, "quote_only");
});

Deno.test("a month later it is read again, and what cannot be read is still said with the note", async () => {
  const time = fakeClock();
  const link = fakeBridge();
  const { executor, reads } = setup(
    [storeItem({
      entityId: portalSupplier,
      supplierName: "Mercado",
      catalogNote: "marketplace",
      catalogNoteAt: new Date(time.start - 40 * 24 * 60 * 60 * 1000).toISOString(),
    })],
    tenantId,
    {
      clock: time.clock,
      serverReading: { method: "none", status: "no_public_catalog", offers: [] },
      browserReadings: () => [browserReading({
        status: "unreadable",
        browserMethod: null,
        offers: [],
      })],
    },
  );
  const output = JSON.parse(
    (await run(executor, { query: "camara 29", suppliers: null }, {
      clientTools: link.bridge,
      deadlineAt: time.start + 80_000,
    })).outputText,
  );
  assertEquals(reads.length, 1, "an old note does not stop a new reading");
  assertEquals(output.items[0].status, "unreadable");
  assertEquals(output.items[0].catalogNote, "marketplace");
});

Deno.test("a supplier that starts selling online is read and the note is not repeated", async () => {
  const { executor, reads } = setup([storeItem({
    catalogNote: "quote_only",
    catalogNoteAt: "2026-10-01T00:00:00Z",
  })]);
  const output = JSON.parse(
    (await run(executor, { query: "motor sellado 118", suppliers: null })).outputText,
  );
  assertEquals(reads.length, 1);
  assertEquals(output.items[0].status, "ok");
  assertEquals(output.items[0].catalogNote, undefined);
});

Deno.test("a quoting supplier that answers «nothing» is still said to quote", async () => {
  const { executor } = setup(
    [storeItem({
      catalogNote: "quote_only",
      catalogNoteAt: "2026-10-01T00:00:00Z",
    })],
    tenantId,
    {
      serverReading: { method: "woocommerce_store_api", status: "no_matches", offers: [] },
    },
  );
  const output = JSON.parse(
    (await run(executor, { query: "neumatico 29", suppliers: null })).outputText,
  );
  assertEquals(output.items[0].status, "no_matches");
  assertEquals(output.items[0].catalogNote, "quote_only");
});

Deno.test("a marketplace stays a marketplace even when it can be read", async () => {
  const { executor } = setup([storeItem({
    catalogNote: "marketplace",
    catalogNoteAt: "2026-10-01T00:00:00Z",
  })]);
  const output = JSON.parse(
    (await run(executor, { query: "motor sellado 118", suppliers: null })).outputText,
  );
  assertEquals(output.items[0].status, "ok");
  assertEquals(output.items[0].catalogNote, "marketplace");
});

Deno.test("the model is told what a measured note means", () => {
  const tool = createDefaultAgentToolRegistry()
    .advertisedFor(authority)
    .find((entry) => entry.name === "check_supplier_stock");
  const description = JSON.stringify(tool ?? null);
  assertEquals(description.includes("`quote_only`"), true);
  assertEquals(description.includes("`marketplace`"), true);
  assertEquals(description.includes("`no_website`"), true);
});
