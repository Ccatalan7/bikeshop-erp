import { assertEquals, assertStringIncludes, assertThrows } from "jsr:@std/assert@1";
import type { AgentToolResultEnvelope, JsonObject } from "./contracts.ts";
import { inventoryCoverageForModel } from "./inventory_coverage.ts";

const args = {
  availability: "any",
  category: null,
  technicalPredicates: [],
  operationalPredicates: [],
};
const empty = {
  mode: "family",
  inStock: 0,
  omittedInStock: 0,
  units: 0,
  sheet: 0,
  nameOnly: 0,
  unverified: 0,
  untracked: 0,
  examples: [],
};
function page(...items: JsonObject[]): AgentToolResultEnvelope {
  return {
    authorityTenantId: "22222222-2222-4222-8222-222222222222",
    asOf: "2026-12-19T12:00:00Z",
    status: items.length ? "success" : "verifiedEmpty",
    items,
    resultCount: items.length,
    totalMatches: items.length,
    hasMore: false,
  };
}
const first = {
  matchedCount: 4,
  trackedCount: 3,
  technicalMatch: "product_spec",
  tracksInventory: true,
  stock: 6,
};
const seen = page(first, { ...first, stock: 0, technicalMatch: "identity_fallback" });
const limited = {
  ...empty,
  sheet: 2,
  nameOnly: 1,
  inStock: 2,
  omittedInStock: 1,
  units: 14,
  unverified: 1,
  examples: ["Producto sin medida"],
  untracked: 1,
};

Deno.test("un top sin más páginas distingue lo disponible fuera de los resultados", () => {
  const top = { ...args, selectionMode: "top_n" };
  const visible = inventoryCoverageForModel(limited, seen, top);
  assertEquals(visible.inStock, 2);
  assertEquals(visible.omittedInStock, 1);
  assertEquals(visible.units, 14);
  assertEquals(visible.unverified, 1);
  assertEquals(visible.canRuleOut, false);
  assertStringIncludes(String(visible.scope), "omittedInStock");
  assertThrows(() =>
    inventoryCoverageForModel(
      limited,
      page(...seen.items.map((row) => ({ ...row, totalStock: limited.units + 1 }))),
      top,
    )
  );
  const allAvailable = inventoryCoverageForModel(
    { ...limited, inStock: 1, omittedInStock: 0, units: 6 },
    seen,
    top,
  );
  assertEquals(String(allAvailable.scope).includes("omittedInStock"), false);
});

Deno.test("sólo una familia sin filtros ni existencias dudosas permite descartar stock", () => {
  const none = page();
  assertEquals(inventoryCoverageForModel(empty, none, args).canRuleOut, true);
  const text = inventoryCoverageForModel({ ...empty, mode: "text" }, none, args);
  assertEquals(text.canRuleOut, false);
  assertStringIncludes(String(text.scope), "familia");
  for (
    const filter of [
      { availability: "in_stock" },
      { category: "Accesorios" },
      { technicalPredicates: [{}] },
      { operationalPredicates: [{}] },
    ]
  ) {
    assertEquals(inventoryCoverageForModel(empty, none, { ...args, ...filter }).canRuleOut, false);
  }
  for (const doubt of [{ untracked: 1 }, { unverified: 1, examples: ["Pieza sin ficha"] }]) {
    assertEquals(inventoryCoverageForModel({ ...empty, ...doubt }, none, args).canRuleOut, false);
  }
  const out = page({ ...first, stock: -2, matchedCount: 1, trackedCount: 1 });
  assertEquals(inventoryCoverageForModel({ ...empty, sheet: 1 }, out, args).canRuleOut, true);
});

Deno.test("no cuenta stock de artículos sin control ni confunde una medida ausente con una ficha", () => {
  const items = page({
    ...first,
    technicalMatch: "not_applicable",
    tracksInventory: false,
    stock: 6,
    matchedCount: 1,
    trackedCount: 0,
  });
  const value = { ...empty, untracked: 1 };
  assertEquals(inventoryCoverageForModel(value, items, args).canRuleOut, false);
  for (
    const change of [{ sheet: 1 }, { nameOnly: 1 }, { untracked: 0 }, { inStock: 1, units: 6 }]
  ) {
    assertThrows(() => inventoryCoverageForModel({ ...value, ...change }, items, args));
  }
});

Deno.test("rechaza recuentos imposibles y ejemplos ajenos al contrato", () => {
  for (
    const change of [
      { mode: "unknown" },
      { unexpected: 1 },
      { sheet: 0 },
      { nameOnly: 0 },
      { sheet: 4 },
      { units: 6 },
      { omittedInStock: 0 },
      { inStock: 3, omittedInStock: 2 },
      { untracked: 0 },
      { unverified: 0 },
      { examples: [{}] },
      { examples: ["á".repeat(81)] },
      { unverified: 6, examples: ["A", "B", "C", "D"] },
      { units: 1.5 },
      { units: "14" },
      { nameOnly: -1 },
      { untracked: Number.MAX_SAFE_INTEGER + 1 },
    ]
  ) {
    assertThrows(() => inventoryCoverageForModel({ ...limited, ...change }, seen, args));
  }
  assertThrows(() => inventoryCoverageForModel(undefined, seen, args));
  assertThrows(() => inventoryCoverageForModel({ ...empty, units: 1 }, page(), args));
  assertThrows(() =>
    inventoryCoverageForModel(limited, seen, { ...args, availability: "in_stock" })
  );
});

Deno.test("la búsqueda de cámaras usa la conclusión y los tres grupos de tubeFit", () => {
  const zero = { count: 0, inStock: 0, units: 0, untracked: 0 };
  const tube = { sheet: zero, nameOnly: zero, unverified: zero, canRuleOut: false };
  const value = { ...empty, mode: "tube" };
  for (const canRuleOut of [true, false]) {
    assertEquals(
      inventoryCoverageForModel(value, page(), args, { ...tube, canRuleOut }).canRuleOut,
      canRuleOut,
    );
  }
  const pending = { ...tube, unverified: { count: 3, inStock: 1, units: 9, untracked: 2 } };
  const visible = inventoryCoverageForModel(
    { ...value, unverified: 1, untracked: 2 },
    page(),
    args,
    pending,
  );
  assertEquals(visible.canRuleOut, false);
  assertThrows(() => inventoryCoverageForModel(value, page(), args, pending));
  assertThrows(() => inventoryCoverageForModel(value, page(), args));
  assertThrows(() => inventoryCoverageForModel(empty, page(), args, tube));
});
