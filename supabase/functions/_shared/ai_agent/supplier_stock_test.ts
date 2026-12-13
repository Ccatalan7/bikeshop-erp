import { assertEquals } from "jsr:@std/assert@1";
import type { AgentAuthority, AgentCapability, JsonObject } from "./contracts.ts";
import type { AgentRpcClient } from "./supabase_user_data.ts";
import { createSupabaseAgentToolExecutor } from "./tool_executor.ts";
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

function setup(items: JsonObject[], tenant = tenantId) {
  const rpcCalls: Array<{ name: string; parameters: JsonObject }> = [];
  const reads: SupplierStoreReadInput[] = [];
  const client: AgentRpcClient = {
    rpc(name, parameters) {
      rpcCalls.push({ name, parameters });
      if (name === "assistant_supplier_stock_v1") return Promise.resolve(envelope(items, tenant));
      if (name === "assistant_record_supplier_store_reading_v1") {
        return Promise.resolve({ recorded: true });
      }
      return Promise.reject(new Error(`unexpected ${name}`));
    },
  };
  const reader: SupplierStoreReader = {
    read(input) {
      reads.push(input);
      return Promise.resolve({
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
      });
    },
  };
  const executor = createSupabaseAgentToolExecutor(client, { supplierStore: reader });
  return { executor, rpcCalls, reads };
}

function run(executor: ReturnType<typeof setup>["executor"], args: JsonObject) {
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
    },
  );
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
  const { executor, reads } = setup([storeItem({ website: null })]);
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
