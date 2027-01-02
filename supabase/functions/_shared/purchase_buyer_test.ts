import { assert, assertEquals } from "https://deno.land/std@0.168.0/testing/asserts.ts";
import {
  type Brief,
  buy,
  type BuyerDeps,
  type Campaign,
  conceptFor,
  foundOptions,
  type Need,
  optimize,
  type Option,
  type Plan,
} from "./purchase_buyer.ts";

const option = (id: string, price: number, over: Partial<Option> = {}): Option => ({
  id,
  units: 1,
  price,
  shipping: 0,
  free_over: null,
  choice: false,
  store: null,
  store_id: null,
  stock: null,
  brand: "ZTTO",
  material: null,
  title: "ZTTO",
  variant: null,
  rating: 4.8,
  reviews: 300,
  sold: 1000,
  described: 4.8,
  arrived: 0,
  grade: 3.5,
  grade_why: null,
  worry: 0,
  trusted: true,
  usual: false,
  days: [9, 14],
  ...over,
});
const need = (key: string, options: Option[], over: Partial<Need> = {}): Need => ({
  need: key,
  label: key,
  count: "unidad",
  wanted: 1,
  monthly: 0,
  have: 0,
  coming: 0,
  must: false,
  loses: 10000,
  sells: [],
  local: null,
  card: null,
  lessons: [],
  options,
  ...over,
});
const brief = (needs: Need[], over: Partial<Brief> = {}): Brief => ({
  today: "2027-01-01",
  tax: 1.19,
  budget: null,
  campaign: null,
  next: null,
  lessons: [],
  paid: [],
  needs,
  ...over,
});
const campaign = (over: Partial<Campaign> = {}): Campaign => ({
  name: "Enero",
  starts_on: "2027-01-01",
  ends_on: "2027-01-03",
  expected: false,
  coupons: [{ code: "ENE", over: 10000, off: 2000 }],
  ...over,
});

Deno.test("las pastillas más caras completan el cupón y bajan el total con IVA", () => {
  const plan = optimize(brief([
    need("pastillas:b01", [option("1:1", 5700, { usual: true }), option("1:2", 5900)]),
    need("piñón", [option("2:1", 6000, { usual: true })]),
  ], { campaign: campaign() }));
  assertEquals(plan.picks.find((p) => p.need === "pastillas:b01")?.option, "1:2");
  assertEquals(plan.totals.listed, 11900);
  assertEquals(plan.totals.coupon?.code, "ENE");
  assertEquals(plan.totals.pay, 9520);
  assertEquals(plan.totals.usual, 11700);
});

Deno.test("Choice suma dos tiendas para el despacho, y las demás van cada una por su lado", () => {
  const cost = (choice: boolean, store_id: string) => {
    const shared = { choice, usual: true, free_over: 10000 };
    return optimize(brief([
      need("maza", [option("1:1", 6000, { ...shared, shipping: 2100, store_id: "a" })]),
      need("motor", [option("2:1", 5900, { ...shared, shipping: 1800, store_id })]),
    ])).totals;
  };
  assertEquals(cost(true, "b").shipping, 0);
  // Con la de siempre en las dos no hay nada que comparar.
  assertEquals(cost(true, "b").usual, null);
  assertEquals(cost(false, "b").shipping, 3900);
  assertEquals(cost(false, "a").shipping, 0);
});

Deno.test("la marca nueva sólo se ofrece si ahorra $1.500 aun perdiendo el cupón", () => {
  const compare = (price: number) =>
    optimize(brief([
      need("maza", [
        option("1:1", 8000),
        option("2:1", price, { trusted: false, brand: "Otra" }),
      ]),
      need("piola", [option("3:1", 5000)]),
    ], { campaign: campaign() }));
  const plan = compare(4120);
  assert(plan.picks.some((p) => p.option === "1:1"));
  assert(!plan.picks.some((p) => p.option === "2:1"));
  assertEquals(plan.totals.usual, null);
  assertEquals(plan.offers.map((o) => [o.option, o.saves]), [["2:1", 1500]]);
  assertEquals(compare(4121).offers, []);
});

Deno.test("van los paquetes justos: sumar uno para el cupón lo decide una persona", () => {
  const packs = (wanted: number, units: number, stock: number) =>
    optimize(brief([
      need("piola", [option("1:1", 6000, { stock, units })], { monthly: 9, wanted }),
    ], { campaign: campaign({ coupons: [{ code: "DOS", over: 10000, off: 6000 }] }) }))
      .picks[0]?.packs;
  assertEquals([packs(1, 1, 9), packs(5, 2, 9), packs(5, 2, 2)], [1, 3, undefined]);
});

Deno.test("lo que suele bajar y lo que se demora en llegar pesan al elegir, no en el total", () => {
  const choose = (first: Partial<Option>, second: Partial<Option>, loses = 10000) =>
    optimize(brief([
      need("disco", [option("1:1", 10000, first), option("2:1", 10300, second)], { loses }),
    ]));
  assertEquals(choose({}, {}).picks[0].option, "1:1");
  const learned = choose({}, { likely: [0.1, 0.1, 0.2] });
  assertEquals([learned.picks[0].option, learned.totals.pay], ["2:1", 10300]);
  assertEquals(choose({ days: [20, 35] }, { days: [7, 12] }).picks[0].option, "2:1");
  assertEquals(choose({ days: [20, 35] }, { days: [7, 12] }, 0).picks[0].option, "1:1");
});

Deno.test("lo que se ahorra es contra el mismo carro con la de siempre, también con su cupón", () => {
  const { totals } = optimize(brief([
    need("pastillas:b01", [option("1:1", 13000, { usual: true }), option("1:2", 12500)]),
  ], { campaign: campaign() }));
  assertEquals([totals.pay, totals.usual], [10120, 10620]);
});

Deno.test("en Chile el precio es por unidad, en AliExpress por paquete", () => {
  const plan = optimize(brief([
    need("pastillas:b01", [option("1:1", 8000, { units: 2 })], {
      wanted: 2,
      count: "par",
      local: { supplier: "Centro", cost: 3550, on: "2027-01-01" },
    }),
  ]));
  assertEquals(plan.picks, []);
  assertEquals(plan.left[0].kind, "local");
});

const january = campaign({ starts_on: "2027-01-08", ends_on: "2027-01-10" });
const motor = need("motor", [option("1:1", 11900)], { loses: 3000, monthly: 2 });

Deno.test("espera si el cupón cubre la venta en riesgo y la fecha está confirmada", () => {
  const buy = (next: Campaign, open: Campaign | null = null) =>
    optimize(brief([motor], { next, campaign: open }));
  assertEquals(buy(january).wait, {
    until: "2027-01-08",
    saves: 2380,
    risks: 1500,
    needs: ["motor"],
  });
  assertEquals(buy({ ...january, expected: true }).wait, null);
  assertEquals(buy(january, campaign()).wait, null);
  assertEquals(buy({ ...january, starts_on: "2027-01-23", ends_on: "2027-01-25" }).wait, null);
});

Deno.test("el cambio de una bici en el taller sale hoy y sólo el motor espera", () => {
  const urgent = need("cambio", [option("2:1", 2000)], { must: true, loses: 0 });
  const plan = optimize(brief([motor, urgent], { next: january }));
  assertEquals(plan.picks.map((p) => p.need), ["cambio"]);
  assertEquals(plan.left.map((p) => [p.need, p.kind]), [["motor", "wait"]]);
  assertEquals(plan.wait?.needs, ["motor"]);
  assertEquals(plan.totals.pay, 2000);
});

Deno.test("se compra todo hoy si dos despachos se comen el cupón", () => {
  const parcel = { choice: true, shipping: 1900, free_over: 11000 };
  const plan = optimize(brief([
    { ...motor, options: [option("1:1", 11900, parcel)] },
    need("cambio", [option("2:1", 2000, parcel)], { must: true }),
  ], { next: january }));
  assertEquals(plan.wait, null);
  assertEquals(plan.totals.pay, 13900);
});

const pads = need("pastillas:b01", [
  option("111:1", 10000, { usual: true }),
  option("222:2", 10600, { grade: 4.5 }),
  option("333:3", 7000, { trusted: false }),
]);
const cart = brief([pads]);
const pick = (option = "111:1", kind: Plan["picks"][number]["kind"] = "price", why = "") => ({
  need: pads.need,
  option,
  packs: 1,
  kind,
  why,
});
const answer = (picks: unknown[], over = {}) => ({
  stop_reason: "end_turn",
  content: [{
    type: "text",
    text: JSON.stringify({ picks, left: [], offers: [], says: "", learned: [], ...over }),
  }],
});
const call = (id: string, name: string, input: unknown) => ({ type: "tool_use", id, name, input });
const deps = (message: Record<string, unknown>, over: Partial<BuyerDeps> = {}): BuyerDeps => ({
  elapsed: () => 0,
  claude: () => Promise.resolve(message),
  search: () => Promise.resolve([]),
  ...over,
});

Deno.test("un id inventado, paquetes imposibles o líneas repetidas no cambian el óptimo", async () => {
  for (const picks of [[pick("999:5")], [{ ...pick(), packs: 2 }], [pick(), pick()], []]) {
    const { plan } = await buy(cart, deps(answer(picks)));
    assertEquals(plan, optimize(cart));
  }
});

Deno.test("Claude sólo puede proponer la marca nueva, incluso si la elige para comprar", async () => {
  const { plan } = await buy(cart, deps(answer([pick("333:3")], { says: "Total $7.000" })));
  assertEquals(plan.picks[0].option, "111:1");
  assertEquals(plan.offers.map((o) => [o.option, o.saves]), [["333:3", 3000]]);
  assertEquals(plan.totals.pay, 10000);
  assertEquals(plan.says, null);
});

Deno.test("más de 5% exige un motivo de calidad, tienda o venta en la línea cambiada", async () => {
  for (const p of [pick("222:2", "price", "Más cara"), pick("222:2", "quality", " ")]) {
    assertEquals((await buy(cart, deps(answer([p])))).plan, optimize(cart));
  }
  const choice = pick("222:2", "quality", "Nota 4,5 en vez de 3,5");
  const { plan, error } = await buy(cart, deps(answer([choice], { totals: { pay: 1 } })));
  assertEquals(error, null);
  assert(plan.reviewed);
  assertEquals(plan.picks, [choice]);
  assertEquals(plan.totals.pay, 10600);
  const capped = { ...cart, budget: 10500 };
  assertEquals((await buy(capped, deps(answer([choice])))).plan, optimize(capped));
});

Deno.test("basta superar $3.000 aunque sea menos de 5%, y el límite exacto se admite", async () => {
  for (const extra of [3000, 3001]) {
    const b = brief([need(pads.need, [option("1", 100000), option("2", 100000 + extra)])]);
    const { plan } = await buy(b, deps(answer([pick("2")])));
    assertEquals(plan.reviewed, extra === 3000);
  }
});

Deno.test("no conviene traerlo, con motivo y memoria tomada de pagos reales", async () => {
  const why = "La variante es para otro freno";
  const b = { ...cart, paid: [{ way: "Choice", off: 0.05, lines: 7 }] };
  const { plan } = await buy(
    b,
    deps(answer([], {
      left: [{ need: pads.need, kind: "not_worth", why }],
      learned: [1, 1, 2, 99],
      says: "Sin repuesto compatible\n" + "x".repeat(120),
    })),
  );
  assert(plan.reviewed);
  assertEquals(plan.picks, []);
  assertEquals(plan.left[0].why, why);
  assertEquals(plan.learned.length, 1);
  assert(plan.learned[0].says.includes("5%"));
  assertEquals(plan.says?.length, 110);
  assert(!plan.says?.includes("\n"));
});

Deno.test("API caída, corte de tokens, rechazo o respuesta ilegible dejan la cuenta segura", async () => {
  for (
    const d of [
      deps({}, { claude: () => Promise.reject(new Error("sin_red")) }),
      deps({ ...answer([pick()]), stop_reason: "max_tokens" }),
      deps({ ...answer([pick()]), stop_reason: "refusal" }),
      deps({ stop_reason: "end_turn", content: [{ type: "text", text: "no sé" }] }),
      deps({ stop_reason: "end_turn", content: [{ type: "text", text: "{}" }] }),
    ]
  ) {
    const result = await buy(cart, d);
    assert(result.error);
    assertEquals(result.plan, optimize(cart));
  }
});

Deno.test("calcular devuelve el pago y cuánto falta al próximo tramo, sin perder la firma", async () => {
  const b = { ...cart, campaign: campaign() };
  const signed = { type: "thinking", thinking: "…", signature: "firma" };
  let turn = 0;
  const { plan } = await buy(
    b,
    deps({}, {
      claude: (request) => {
        assertEquals(request.thinking, { type: "adaptive" });
        assert(!("tool_choice" in request));
        if (++turn === 1) {
          return Promise.resolve({
            stop_reason: "tool_use",
            content: [signed, call("c1", "calcular", { picks: [pick("222:2")] })],
          });
        }
        const messages = request.messages as { content: { text?: string; content: string }[] }[];
        assertEquals<unknown>(messages[1].content[0], signed);
        const result = JSON.parse(messages[2].content[0].content);
        assertEquals([result.pay, result.shipping, result.coupon], [10600, 0, null]);
        assertEquals(result.next, { code: "ENE", off: 2380, missing: 1300 });
        return Promise.resolve(answer([pick()]));
      },
    }),
  );
  assert(plan.reviewed);
  assertEquals(turn, 2);
});

Deno.test("buscar agota sus tres cupos, el nuevo id sirve en calcular y en el cierre", async () => {
  const queries: string[] = [];
  let turn = 0;
  const { plan } = await buy(
    cart,
    deps({}, {
      search: (n, words) => {
        assertEquals(n.need, pads.need);
        queries.push(words);
        return Promise.resolve([option("444:1", 8000), option("333:3", 1)]);
      },
      claude: (request) => {
        if (++turn === 1) {
          const content = Array.from(
            { length: 5 },
            (_, i) => call("b" + i, "buscar", { need: pads.need, words: "brake pads " + i }),
          );
          content.push(call("c", "calcular", { picks: [pick("444:1")] }));
          return Promise.resolve({ stop_reason: "tool_use", content });
        }
        const messages = request.messages as {
          content: { is_error: boolean; content: string }[];
        }[];
        const results = messages[2].content;
        assertEquals(JSON.parse(results[0].content).options[0].id, "444:1");
        assertEquals([results[2].is_error, results[3].is_error], [false, true]);
        assertEquals(JSON.parse(results[5].content).pay, 8000);
        return Promise.resolve(answer([pick("444:1")]));
      },
    }),
  );
  assertEquals(queries.length, 3);
  assert(plan.reviewed);
  assertEquals(plan.picks[0].option, "444:1");
  assertEquals(plan.totals.pay, 8000);
  assertEquals(pads.options.length, 3);
});

Deno.test("a los 110 segundos no parte otra vuelta, pero alcanza a guardar la primera", async () => {
  let ms = 109999, turns = 0;
  const { plan, error } = await buy(
    cart,
    deps({}, {
      elapsed: () => ms,
      claude: () => {
        turns++;
        return Promise.resolve({
          stop_reason: "tool_use",
          content: [call("b", "buscar", { need: pads.need, words: "B01S" })],
        });
      },
      search: () => {
        ms = 110000;
        return Promise.resolve([option("444:1", 8200)]);
      },
    }),
  );
  assertEquals(turns, 1);
  assertEquals(error, "out_of_time");
  assert(!plan.reviewed);
  assertEquals(plan.totals.pay, 8200);
});

Deno.test("sin pérdida por esperar, la próxima campaña puede justificar el paquete más caro", () => {
  const b = brief([
    need("pastillas", [option("1", 11700), option("2", 11900)], { loses: 0 }),
  ], { next: { ...january, expected: true } });
  assertEquals(optimize(b).wait?.saves, 990);
  b.needs[0].options[1].grade = 2;
  assertEquals(optimize(b).wait, null);
  b.needs[0].options[1].grade = 4;
  b.needs[0].options[1].trusted = false;
  assertEquals(optimize(b).wait, null);
});

Deno.test("a 21 días se puede esperar, pero en empate se compra. Lo que hay cubre parte del plazo", () => {
  const b = brief([{ ...motor, monthly: 3, have: 1, loses: 3028 }], {
    next: { ...january, starts_on: "2027-01-22", ends_on: "2027-01-25" },
  });
  assertEquals(optimize(b).wait?.risks, 2379);
  b.needs[0].loses = 3029;
  assertEquals(optimize(b).wait, null);
});

Deno.test("pesan los pesos en riesgo, y la oferta se mide contra el carro finalmente revisado", async () => {
  const n = need(pads.need, [
    option("1", 10000, { worry: 0.1 }),
    option("2", 10500, { usual: true }),
    ...[9000, 8000, 7000, 6000].map((price) => option(String(price), price, { trusted: false })),
  ]);
  const b = brief([n]);
  assertEquals(optimize(b).picks[0].option, "2");
  // Una por cosa: sin revisión, la que más baja; revisado, la que propone Claude.
  assertEquals(optimize(b).offers.map((o) => o.option), ["6000"]);
  const { plan } = await buy(
    b,
    deps(answer([pick("1")], {
      offers: [{ need: pads.need, option: "8000", why: "Mejor nota" }, {
        need: pads.need,
        option: "1",
        why: "no es nueva",
      }],
    })),
  );
  assertEquals(plan.offers, [{ need: pads.need, option: "8000", saves: 2000, why: "Mejor nota" }]);
});

Deno.test("la confianza viene de la base y nunca revierte una duda de calce", () => {
  const judged = [{ item_id: "9", sku_id: "1", fits: "yes", units: 1, grade: 3, reviews: 60 }];
  const saved = [option("9:1", 5950), option("8:2", 100)];
  assertEquals(foundOptions(saved, judged, [], 1.19), [saved[0]]);
  const doubt = [{ ...judged[0], fits: "doubt" }];
  assertEquals(foundOptions({ options: saved }, doubt, [], 1.19)[0].trusted, false);
  const q = { item_id: "9", sku_id: "1", state: "ok", price: 5000, price_include_tax: false };
  assertEquals(foundOptions(null, judged, [q], 1.19), []);
  const [fresh] = foundOptions(null, judged, [{ ...q, shipping: 0 }], 1.19);
  assertEquals([fresh.id, fresh.price, fresh.trusted], ["9:1", 5950, false]);
  const card = { words: ["a", "b", "c"], must: ["B01S"], avoid: [] };
  const concept = conceptFor({ ...pads, card }, "brake pads B01S");
  assertEquals(concept.card?.words, ["brake pads B01S"]);
  assertEquals(concept.card?.must, card.must);
});

Deno.test("una respuesta final que llega tarde se descarta aunque el JSON sea válido", async () => {
  let ms = 0;
  const { plan, error } = await buy(
    cart,
    deps({}, {
      elapsed: () => ms,
      claude: () => {
        ms = 135000;
        return Promise.resolve(answer([pick()]));
      },
    }),
  );
  assertEquals(error, "out_of_time");
  assertEquals(plan, optimize(cart));
});

Deno.test("la memoria distingue los tramos observados de una fecha probable", async () => {
  const close = deps(answer([pick()], { learned: [1] }));
  const { plan } = await buy({ ...cart, campaign: campaign() }, close);
  assertEquals(plan.learned, [{
    need: null,
    says: "Enero · 2027-01-01 al 2027-01-03 · Cupón de $2.380 desde $11.900 con IVA",
  }]);
  const probable = await buy({ ...cart, next: { ...january, expected: true } }, close);
  assertEquals(probable.plan.learned, []);
});

Deno.test("si una bici excede la caja se muestra lo que falta y no se agrega otra línea", () => {
  const now = { ...motor, must: true };
  const plan = optimize(brief([now, pads], { budget: 11000, next: january }));
  assertEquals(plan.picks.map((p) => p.need), [now.need]);
  assertEquals(plan.wait, null);
  assert(plan.says?.includes("$900"));
});
