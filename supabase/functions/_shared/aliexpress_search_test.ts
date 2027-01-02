import { assert, assertEquals, assertRejects, assertStringIncludes } from "jsr:@std/assert@1";
import { atLeast, type Listing, readListing } from "./aliexpress_catalog.ts";
import { AliExpressError } from "./aliexpress_client.ts";
import {
  check,
  fingerprint,
  namedAlike,
  otherMeasure,
  parseThings,
  pickListings,
  readSameThings,
  sameThingRequest,
  type SearchDeps,
  searchThing,
  statedUnits,
} from "./aliexpress_search.ts";

// Todo lo de aquí es inventado.
type Row = Record<string, unknown>;
const place = { country: "CL", currency: "CLP", language: "es_ES" };

const asked = {
  product_id: "p1",
  need: "pastillas:z01",
  label: "Pastillas Z01",
  name: "Pastillas Epsilon Z01 semimetálicas",
  units: 10,
  count: "par",
  photo: "https://ae01.alicdn.com/kf/a.jpg",
  item_id: "1005000000000001",
  title: "Epsilon 4 pares de pastillas",
  variant: "Color: EP-01B",
  pack: 4,
  price: 6000,
  buyable: true,
  properties: { "Nombre de la marca": "Epsilon", Material: "Semi-Metallic" },
  known: [{ item_id: "1005000000000001", sku_id: "11" }],
};
const thing = parseThings([asked])[0];

const listing = (over: Partial<Listing> = {}): Listing => ({
  item_id: "1005000000000002",
  title: "Epsilon 4 pares de pastillas de freno",
  photo_url: "https://ae01.alicdn.com/kf/b.jpg",
  rating: 4.8,
  reviews: 300,
  sold: 900,
  store: "Tienda de prueba",
  described: 4.8,
  ships: 4.8,
  choice: true,
  properties: { "Nombre de la marca": "EPSILON" },
  variants: [
    { sku_id: "21", variant: "Color: EP-01B", price: 5000, stock: 50 },
    { sku_id: "22", variant: "Color: EP-02B", price: 5100, stock: 50 },
  ],
  ...over,
});
const found = (id: string, over: Row = {}): Row => ({
  product_id: id,
  evaluate_rate: "4.8",
  latest_volume: "900+",
  similarity_score: "0.9",
  target_sale_price: "5000",
  target_sale_price_currency: "CLP",
  product_title: "Pastillas",
  ...over,
});

Deno.test("lo que entrega la base se lee entero, y lo que no se puede buscar no va", () => {
  assertEquals(thing.units, 10);
  assertEquals(thing.known, [{ item_id: "1005000000000001", sku_id: "11" }]);
  const bare = parseThings([{
    product_id: "p2",
    need: "maza:32",
    name: "Maza",
    photo: "https://x.cl/a.jpg",
  }]);
  assertEquals([bare[0].count, bare[0].pack, bare[0].buyable, bare[0].judged], [
    "unidad",
    1,
    false,
    [],
  ]);
  assertEquals(parseThings([{ ...asked, photo: null }, null, "x"]), []);
  assertEquals(parseThings(null), []);
  // Sin foto se busca por su texto.
  const blind = parseThings([{ ...asked, photo: null, query: "Disco Epsilon 160" }])[0];
  assertEquals([blind.photo, blind.query, thing.query], [null, "Disco Epsilon 160", null]);
});

Deno.test("de un título cuenta lo que nombra lo mismo, sin tildes ni palabras cortas", () => {
  const query = "Disco de freno Epsilon G3 160 mm";
  assertEquals(namedAlike(query, "EPSILON Rotor G3 de 160mm, disco para freno"), 0.8);
  assertEquals(namedAlike(query, "Epsilon disco freno G3 160 180"), 1);
  assertEquals(namedAlike(query, "Casco de bicicleta"), 0);
  assertEquals(namedAlike("Válvula", "valvula tubeless"), 1);
  assertEquals(namedAlike("de la", "de la"), 0);
});

Deno.test("«2500+» y «10,000+» son al menos ésas", () => {
  assertEquals(["2614", "2500+", "10,000+", "", null, "muchas"].map(atLeast), [
    2614,
    2500,
    10000,
    0,
    0,
    0,
  ]);
});

Deno.test("se abren las de buena nota, con ventas, parecidas y que puedan costar menos", () => {
  const rows = [
    found("30"),
    found("31", { evaluate_rate: "4.5" }),
    found("32", { evaluate_rate: "" }),
    found("33", { latest_volume: "49" }),
    found("34", { similarity_score: "0.3" }),
    // Lo que falta cuesta hoy 3 paquetes de $6.000.
    found("35", { target_sale_price: "18100" }),
    found("36", { target_sale_price: "18000", similarity_score: "0.7" }),
    found("37", { similarity_score: "0.75", product_title: "Pastillas Epsilon Z-01 y otras" }),
    found("1005000000000001", { similarity_score: "0.99" }),
    found("30", { similarity_score: "0.8" }),
  ];
  assertEquals(pickListings(rows, thing, place), ["37", "30", "36"]);
  // Si la de siempre no se puede comprar, cualquier precio sirve.
  assertEquals(pickListings(rows, { ...thing, buyable: false }, place), ["37", "30", "35", "36"]);
  const many = Array.from({ length: 30 }, (_, at) => found(`4${at}`));
  assertEquals(pickListings(many, thing, place).length, 8);
  // Por texto no viene el parecido ni la nota en estrellas: vale lo que nombra.
  const texts = [
    found("50", { similarity_score: undefined, evaluate_rate: "97.8%", named: 0.8 }),
    found("51", { similarity_score: undefined, evaluate_rate: undefined, named: 0.4 }),
    found("52", { similarity_score: undefined, latest_volume: "12", named: 1 }),
  ];
  assertEquals(pickListings(texts, thing, place), ["50"]);
});

Deno.test("cuántas trae, contadas como las cuenta el taller", () => {
  assertEquals(statedUnits("4 pairs Semi-metallic", "par"), 4);
  assertEquals(statedUnits("4pcs", "par"), 2);
  assertEquals(statedUnits("Resin 1Pair", "par"), 1);
  assertEquals(statedUnits("160-G3 2pc", "unidad"), 2);
  assertEquals(statedUnits("1 par", "unidad"), 2);
  assertEquals(statedUnits("200 pcs", "caja de 100"), 2);
  assertEquals(statedUnits("50 pcs", "caja de 100"), 0.5);
  assertEquals(statedUnits("2 sets", "juego"), 2);
  assertEquals(statedUnits("L F R R", "juego"), null);
  // Un título que las nombra todas no dice cuántas trae ésta.
  assertEquals(statedUnits("1 par, 2 pares y 4 pares", "par"), null);
});

Deno.test("una medida de la misma clase que no es la misma, se nota", () => {
  assert(otherMeasure("Color: G3 160mm 2pcs", "180mm"));
  assert(otherMeasure("Maza trasera 32H 135x10mm", "Rear 36 Holes"));
  assert(otherMeasure("Maza trasera 135x10mm", "142x12mm"));
  assert(otherMeasure("Cassette 9 velocidades", "10 speed"));
  assert(!otherMeasure("Maza trasera 32H 135x10mm", "Rear 32Holes Black"));
  assert(!otherMeasure("Color: G3 160mm 2pcs", "G3 2pcs"));
  assert(!otherMeasure("", "180mm"));
});

Deno.test("lo que dice Claude se contrasta con la marca, la medida y la cuenta", () => {
  const four = { units: 4, sure: true };
  const first = listing().variants[0];
  assertEquals(check(thing, listing(), first, four), { verdict: "same", differs: null });
  assertEquals(check(thing, listing(), first, { ...four, sure: false }), {
    verdict: "unsure",
    differs: "duda",
  });
  assertEquals(check(thing, listing(), first, { ...four, sure: false, missing: "material" }), {
    verdict: "unsure",
    differs: "material",
  });
  assertEquals(
    check(thing, listing({ properties: { "Nombre de la marca": "Zeta" } }), first, four),
    { verdict: "other", differs: "marca" },
  );
  // Sin marca declarada no se adivina que es otra.
  assertEquals(
    check(thing, listing({ properties: { "Nombre de la marca": "NONE" } }), first, four).verdict,
    "same",
  );
  // El título dice 4 pares: diez no calza.
  assertEquals(check(thing, listing(), first, { units: 10, sure: true }), {
    verdict: "unsure",
    differs: "cantidad",
  });

  const disc = {
    ...thing,
    need: "disco:160",
    name: "Disco G3",
    variant: "G3 160mm 2pcs",
    count: "unidad",
  };
  const rotors = listing({
    title: "Rotor 140 160 180 203",
    variants: [
      { sku_id: "1", variant: "160-G3 2pc", price: 1, stock: 1 },
      { sku_id: "2", variant: "180-G3 2pc", price: 1, stock: 1 },
    ],
  });
  const two = { units: 2, sure: true };
  assertEquals(check(disc, rotors, rotors.variants[0], two).verdict, "same");
  assertEquals(check(disc, rotors, rotors.variants[1], two), {
    verdict: "other",
    differs: "medida",
  });
  // Ni la variante ni el título dicen la medida.
  const silent = listing({
    title: "Rotor",
    variants: [{ sku_id: "1", variant: "2pc", price: 1, stock: 1 }],
  });
  assertEquals(check(disc, silent, silent.variants[0], two), {
    verdict: "unsure",
    differs: "medida",
  });
});

Deno.test("a Claude va la pieza del taller y cada publicación con sus variantes numeradas", () => {
  const request = sameThingRequest(
    thing,
    [listing({ properties: { Origen: "CN", Material: "Resina" } }), listing()],
    { media_type: "image/jpeg", data: "AAAA" },
    [null, { media_type: "image/webp", data: "BBBB" }],
  );
  const content = (request.messages as Row[])[0].content as Row[];
  assertEquals(content.map((block) => block.type), ["text", "image", "text", "text", "image"]);
  assertStringIncludes(String(content[0].text), "se cuenta por: par\nese paquete trae: 4");
  assertStringIncludes(
    String(content[2].text),
    "publicación 1\ntítulo: Epsilon 4 pares de pastillas de freno\nficha: Material: Resina\n",
  );
  assertStringIncludes(String(content[2].text), "2 | Color: EP-02B | $5100");
  assertEquals((content[4].source as Row).media_type, "image/webp");

  const blind = sameThingRequest(thing, [listing()], null, [null]);
  const words = (blind.messages as Row[])[0].content as Row[];
  assertEquals(words.map((block) => block.type), ["text", "text"]);
  assert(String(words[0].text).endsWith("sin foto"));
});

const answer = (listings: Row[], stop = "end_turn"): Row => ({
  stop_reason: stop,
  content: [{ type: "text", text: JSON.stringify({ listings }) }],
});

Deno.test("vuelven sólo variantes que se mandaron, y lo mirado sin nada queda anotado", () => {
  const usual = listing({
    item_id: "1005000000000001",
    variants: [{ sku_id: "11", variant: "EP-01B", price: 1, stock: 1 }, {
      sku_id: "12",
      variant: "EP-01B 10 pairs",
      price: 1,
      stock: 1,
    }],
  });
  const sent = [{ listing: listing(), seen: "a", alike: 0.95 }, { listing: usual, seen: "b" }, {
    listing: listing({ item_id: "3" }),
    seen: "c",
  }];
  const { finds, failure } = readSameThings(
    answer([
      {
        listing: 1,
        variants: [{ variant: 1, units: 4, sure: true }, { variant: 9, units: 4, sure: true }, {
          variant: 1,
          units: 4,
          sure: true,
        }],
        differs: "nada",
      },
      // La que ya se compra no se anota de nuevo.
      {
        listing: 2,
        variants: [{ variant: 1, units: 4, sure: true }, { variant: 2, units: 10, sure: true }],
        differs: "nada",
      },
      { listing: 3, variants: [], differs: "modelo" },
      { listing: 8, variants: [], differs: "nada" },
    ]),
    thing,
    sent,
  );
  assertEquals(failure, null);
  assertEquals(
    finds.map((
      find,
    ) => [find.item_id, find.sku_id, find.verdict, find.units, find.differs, find.seen]),
    [
      ["1005000000000002", "21", "same", 4, null, "a"],
      ["1005000000000001", "12", "same", 10, null, "b"],
      ["3", "", "other", 1, "modelo", "c"],
    ],
  );
  assertEquals(finds.map((find) => find.alike), [0.95, null, null]);
  // En una duda queda dicho qué falta saber.
  const doubt = readSameThings(
    answer([{
      listing: 1,
      variants: [{ variant: 1, units: 4, sure: false, missing: "color" }],
      differs: "nada",
    }]),
    thing,
    sent,
  ).finds[0];
  assertEquals([doubt.verdict, doubt.differs], ["unsure", "color"]);
  assertEquals(readSameThings(answer([], "max_tokens"), thing, sent).failure, "respuesta_cortada");
  assertEquals(readSameThings(answer([]), thing, sent).failure, "respuesta_invalida");
  assertEquals(readSameThings({ content: [] }, thing, sent).failure, "respuesta_invalida");
});

// ---------------------------------------------------------------------------

const sku = (id: string, variant: string, price: string, stock = 100): Row => ({
  sku_id: id,
  offer_sale_price: price,
  sku_price: price,
  currency_code: "CLP",
  price_include_tax: false,
  sku_available_stock: stock,
  ae_sku_property_dtos: {
    ae_sku_property_d_t_o: [{
      sku_property_name: "Color",
      property_value_definition_name: variant,
    }],
  },
});
const product = (title: string, skus: Row[], over: Row = {}): Row => ({
  rsp_code: 200,
  result: {
    ae_item_base_info_dto: {
      subject: title,
      product_status_type: "onSelling",
      avg_evaluation_rating: "4.8",
      evaluation_count: "300",
      sales_count: "900+",
      ...over,
    },
    ae_store_info: { store_name: "Tienda", store_id: 1 },
    ae_item_sku_info_dtos: { ae_item_sku_info_d_t_o: skus },
    ae_item_properties: {
      ae_item_property: [{ attr_name: "Nombre de la marca", attr_value: "Epsilon" }],
    },
    ae_multimedia_info_dto: {
      image_urls: "https://ae01.alicdn.com/kf/p.jpg;https://ae01.alicdn.com/kf/q.jpg",
    },
  },
});
const freight = (cents: string): Row => ({
  result: {
    success: true,
    delivery_options: {
      delivery_option_d_t_o: [{
        shipping_fee_cent: cents,
        shipping_fee_currency: "CLP",
        free_shipping: false,
        min_delivery_days: 7,
        max_delivery_days: 15,
      }],
    },
  },
});

function deps(
  over: Partial<SearchDeps> & {
    products?: Record<string, Row>;
    rows?: Row[];
    texts?: Row[];
  } = {},
) {
  const calls: [string, Row][] = [];
  const photos: string[] = [];
  const questions: Row[] = [];
  const all: SearchDeps = {
    place,
    ask: (method, params) => {
      calls.push([method, params]);
      if (method === "aliexpress.ds.image.searchV2") {
        return Promise.resolve({ result: { ret: true, data: { data: over.rows ?? [] } } });
      }
      if (method === "aliexpress.ds.text.search") {
        return Promise.resolve({ data: { products: { product: over.texts ?? [] } } });
      }
      if (method === "aliexpress.ds.freight.query") return Promise.resolve(freight("1500"));
      return Promise.resolve(over.products?.[String(params.product_id)] ?? { rsp_code: 605 });
    },
    photo: (url) => {
      photos.push(url);
      return Promise.resolve({ media_type: "image/jpeg", data: "AAAA" });
    },
    claude: (request) => {
      questions.push(request);
      return Promise.resolve(answer([
        { listing: 1, variants: [], differs: "modelo" },
        { listing: 2, variants: [{ variant: 1, units: 4, sure: true }], differs: "nada" },
      ]));
    },
    ...over,
  };
  return { all, calls, photos, questions };
}

const market = {
  rows: [found("2"), found("3")],
  products: {
    "1005000000000001": product("Epsilon 4 pares", [
      sku("11", "EP-01B", "6000"),
      sku("12", "EP-09", "6000"),
    ]),
    "2": product("Epsilon 4 pares", [sku("21", "EP-01B", "5000"), sku("22", "EP-02B", "5000")]),
    "3": product("Epsilon 4 pares", [sku("31", "EP-01B", "4000")], { evaluation_count: "19" }),
  },
};

Deno.test("de cada cosa: su foto, las publicaciones, Claude una vez, y precio con envío", async () => {
  const { all, calls, photos, questions } = deps(market);
  const result = await searchThing(thing, all);
  assertEquals(result.error, null);
  assertEquals(result.looked, 3);
  assertEquals(questions.length, 1);
  // La de pocas reseñas ni se pregunta; la de siempre sí, por sus otros paquetes.
  const content = (questions[0].messages as Row[])[0].content as Row[];
  assertEquals(content.filter((block) => String(block.text).startsWith("publicación")).length, 2);
  assertEquals(photos, [
    "https://ae01.alicdn.com/kf/a.jpg",
    "https://ae01.alicdn.com/kf/p.jpg_480x480.jpg",
    "https://ae01.alicdn.com/kf/p.jpg_480x480.jpg",
  ]);
  assertEquals(result.finds.map((find) => [find.item_id, find.sku_id, find.verdict]), [
    ["1005000000000001", "", "other"],
    ["2", "21", "same"],
  ]);
  // Diez pares, de a cuatro: tres paquetes.
  assertEquals(
    result.quotes.map((
      quote,
    ) => [quote.item_id, quote.sku_id, quote.packs, quote.price, quote.shipping, quote.state]),
    [["2", "21", 3, 5000, 1500, "ok"]],
  );
  const orders = calls.filter(([method]) => method.endsWith("searchV2"))
    .map(([, params]) => JSON.parse(String(params.param0)).sort_type);
  assertEquals(orders, ["price", "orders"]);
  assertEquals(calls.filter(([method]) => method.endsWith("freight.query")).length, 1);
});

Deno.test("sin foto, o si la de siempre no está, se busca también por su texto", async () => {
  const texts = [
    { itemId: "2", title: "Epsilon 4 pares de pastillas", orders: "900+", evaluateRate: "97.8%" },
    { itemId: "4", title: "Casco Epsilon", orders: "5,000+", evaluateRate: "99%" },
  ];
  const { all, calls, photos, questions } = deps({
    ...market,
    texts,
    claude: (request) => {
      questions.push(request);
      return Promise.resolve(
        answer([{ listing: 1, variants: [{ variant: 1, units: 4, sure: true }], differs: "nada" }]),
      );
    },
  });
  const blind = {
    ...thing,
    photo: null,
    query: "Pastillas Epsilon 4 pares",
    item_id: null,
    title: null,
    known: [],
  };
  const result = await searchThing(blind, all);
  assertEquals(calls.map(([method]) => method), [
    "aliexpress.ds.text.search",
    "aliexpress.ds.product.get",
    "aliexpress.ds.freight.query",
  ]);
  assertEquals([calls[0][1].keyWord, calls[0][1].countryCode, calls[0][1].currency], [
    "Pastillas Epsilon 4 pares",
    "CL",
    "CLP",
  ]);
  assertEquals(photos, ["https://ae01.alicdn.com/kf/p.jpg_480x480.jpg"]);
  assertEquals(result.finds.map((find) => [find.sku_id, find.verdict, find.alike]), [
    ["21", "same", null],
  ]);
  assertEquals(result.quotes.map((quote) => quote.shipping), [1500]);

  // Con foto y texto van las dos, y si una falla queda la otra.
  const both = deps({ ...market, texts });
  const inner = both.all.ask;
  both.all.ask = (method, params) =>
    method.endsWith("text.search")
      ? Promise.reject(new AliExpressError("timeout"))
      : inner(method, params);
  const usual = await searchThing({ ...thing, query: "Pastillas Epsilon 4 pares" }, both.all);
  assertEquals(usual.finds.map((find) => find.alike), [null, 0.9]);
});

Deno.test("si ninguna es segura, las dudas van con su precio: una por publicación", async () => {
  const doubtful = (index: number) => ({
    listing: index,
    variants: [
      { variant: 1, units: 4, sure: false, missing: "material" },
      { variant: 2, units: 4, sure: false, missing: "material" },
    ],
    differs: "nada",
  });
  const listings = Object.fromEntries(
    ["2", "3", "4", "5"].map((id, at) => [
      id,
      product("Epsilon 4 pares", [
        sku(`${id}1`, "EP-01B", "9000"),
        sku(`${id}2`, "EP-01C", String(8000 - at)),
      ]),
    ]),
  );
  const { all, calls } = deps({
    rows: ["2", "3", "4", "5"].map((id, at) =>
      found(id, { similarity_score: String(0.6 + at / 10) })
    ),
    products: listings,
    claude: () => Promise.resolve(answer([1, 2, 3, 4].map(doubtful))),
  });
  const alone = { ...thing, item_id: null, title: null, known: [], buyable: false };
  const result = await searchThing(alone, all);
  assertEquals(result.finds.length, 8);
  assert(result.finds.every((find) => find.verdict === "unsure" && find.differs === "material"));
  // Las tres más parecidas, y de cada una la opción que sale menos.
  assertEquals(result.quotes.map((quote) => [quote.item_id, quote.sku_id, quote.shipping]), [
    ["5", "52", 1500],
    ["4", "42", 1500],
    ["3", "32", 1500],
  ]);
  assertEquals(calls.filter(([method]) => method.endsWith("freight.query")).length, 3);
});

Deno.test("lo que ya se miró y no cambió no se pregunta de nuevo", async () => {
  const seen = async (id: string) =>
    await fingerprint(readListing(id, market.products[id as "2"], place)!);
  const judged = await Promise.all(
    ["1005000000000001", "2"].map(async (item_id) => ({ item_id, seen: await seen(item_id) })),
  );
  const { all, questions } = deps(market);
  assertEquals(await searchThing({ ...thing, judged }, all), {
    looked: 3,
    finds: [],
    quotes: [],
    error: null,
  });
  assertEquals(questions.length, 0);
  // Cambió el título de una: ésa sí.
  const changed = deps({
    ...market,
    products: {
      ...market.products,
      "2": product("Epsilon 4 pares, nueva", [sku("21", "EP-01B", "5000")]),
    },
    claude: () =>
      Promise.resolve(
        answer([{ listing: 1, variants: [{ variant: 1, units: 4, sure: true }], differs: "nada" }]),
      ),
  });
  const again = await searchThing({ ...thing, judged }, changed.all);
  assertEquals(again.finds.map((find) => find.sku_id), ["21"]);
});

Deno.test("una falla se dice con su código y no inventa nada", async () => {
  const blind = deps({ ...market, photo: () => Promise.resolve(null) });
  assertEquals((await searchThing(thing, blind.all)).error, "photo_unreadable");

  // Un orden que falla deja al otro; el envío que no contesta deja el precio.
  let turn = 0;
  const half = deps(market);
  const inner = half.all.ask;
  half.all.ask = (method, params) => {
    if (method.endsWith("searchV2") && turn++ === 0) {
      return Promise.reject(new AliExpressError("timeout"));
    }
    if (method.endsWith("freight.query")) return Promise.reject(new AliExpressError("freight_508"));
    return inner(method, params);
  };
  const result = await searchThing(thing, half.all);
  assertEquals(result.finds.length, 2);
  assertEquals([result.quotes[0].price, result.quotes[0].shipping, result.quotes[0].error], [
    5000,
    undefined,
    "freight_508",
  ]);

  const down = deps({ ...market, ask: () => Promise.reject(new AliExpressError("timeout")) });
  await assertRejects(() => searchThing(thing, down.all), AliExpressError, "timeout");

  const mute = deps({ ...market, claude: () => Promise.resolve(answer([], "refusal")) });
  assertEquals(await searchThing(thing, mute.all), {
    looked: 3,
    finds: [],
    quotes: [],
    error: "rechazo",
  });
});
