import { assert, assertEquals } from "https://deno.land/std@0.168.0/testing/asserts.ts";
import { type Listing } from "./aliexpress_catalog.ts";
import {
  type Card,
  cardRequest,
  checkOption,
  type Concept,
  guideFor,
  judgeRequest,
  parseConcepts,
  pickForConcept,
  readCard,
  readJudged,
  searchConcept,
} from "./purchase_concepts.ts";

const card: Card = {
  words: ["B01S disc brake pads", "MT200 brake pads 4 pairs"],
  must: ["Forma B01S, de dos pistones", "Resina o semimetálica"],
  proof: ["B01S", "B03S", "MS-01B", "DS01"],
  avoid: ["Shimano original barata: suele ser falsa"],
};
const pads = (over: Partial<Concept> = {}): Concept => ({
  need: "pastillas:b01",
  label: "Pastillas de disco B01",
  units: 8,
  per_year: 63,
  count: "par",
  facts: [{ label: "Forma", value: "B01S", decisive: true }],
  differs: [{ label: "Compuesto", values: ["Cerámico", "Resina"] }],
  sells: [
    {
      product_id: "p-ztto",
      name: "Pastillas ZTTO MS01B",
      brand: "ZTTO",
      price: 8000,
      cost: 1500,
      sold_year: 55,
      grade: 3.5,
    },
    {
      product_id: "p-bucklos",
      name: "Pastillas Bucklos B01S resina",
      brand: "Bucklos",
      price: 8000,
      cost: 1500,
      sold_year: 0,
      grade: 3,
    },
  ],
  usual: { item_id: "111", title: "ZTTO 4 pares", variant: "Color: MS-01B" },
  photo: null,
  card,
  lessons: [],
  judged: [],
  ...over,
});
const listing = (over: Partial<Listing> = {}): Listing => ({
  item_id: "222",
  title: "BUCKLOS pastilla de freno de disco de resina para SHIMANO B01S",
  photo_url: null,
  rating: 4.8,
  reviews: 2591,
  sold: 5000,
  store: "BUCKLOS Official Store",
  described: 4.8,
  ships: 4.8,
  choice: true,
  properties: { "Nombre de la marca": "BUCKLOS" },
  variants: [
    { sku_id: "s4", variant: "Color: Resin 4Pairs", price: 5600, stock: 82 },
    { sku_id: "s10", variant: "Color: Resin 10Pairs", price: 12000, stock: 39 },
  ],
  ...over,
});
const reply = (answer: unknown) => ({
  stop_reason: "end_turn",
  content: [{ type: "text", text: JSON.stringify(answer) }],
});
const judged = (variants: unknown[], over: Record<string, unknown> = {}) =>
  reply({
    listings: [{
      listing: 1,
      brand: "BUCKLOS",
      grade_why: "económica que cumple",
      why: "",
      grade: 4,
      variants,
      ...over,
    }],
  });
const line = (over: Record<string, unknown> = {}) => ({
  variant: 2,
  says: "B01S, Resin 10Pairs",
  material: "resina",
  why: "",
  units: 10,
  same_as: 2,
  fits: "yes",
  ...over,
});
const row = (id: string, title: string, orders: string, positive = "96.0") => ({
  product_id: id,
  product_title: title,
  latest_volume: orders,
  positive,
});

Deno.test("otra marca que calza se acepta, con la nota que le puso el taller y su producto", () => {
  const { options, failure } = readJudged(judged([line()]), pads(), card, [{
    listing: listing(),
    seen: "x",
  }]);
  assertEquals(failure, null);
  assertEquals(options.length, 1);
  assertEquals(options[0].fits, "yes");
  assertEquals(options[0].units, 10);
  assertEquals(options[0].brand, "BUCKLOS");
  // Claude dijo 4; el taller ya le puso 3.
  assertEquals(options[0].grade, 3);
  assertEquals(options[0].product_id, "p-bucklos");
});

Deno.test("otra marca nunca queda como el producto de siempre", () => {
  const { options } = readJudged(judged([line({ same_as: 1 })]), pads(), card, [{
    listing: listing(),
    seen: "x",
  }]);
  assertEquals(options[0].product_id, null);
});

Deno.test("si la publicación separa por código, vale sólo la opción que lo dice", () => {
  const many = listing({
    title: "ZTTO 4 pares de pastillas",
    variants: [
      { sku_id: "a", variant: "Color: MS-02D", price: 6000, stock: 9 },
      { sku_id: "b", variant: "Color: MS-01B", price: 6000, stock: 9 },
    ],
  });
  const said = { fits: "yes" as const, units: 4, says: "MS-02D", why: null };
  assertEquals(checkOption(pads(), card, many, many.variants[0], said).fits, "no");
  assertEquals(
    checkOption(pads(), card, many, many.variants[1], { ...said, says: "MS-01B" }).fits,
    "yes",
  );
});

Deno.test("la medida del concepto manda sobre lo que diga el título", () => {
  const rotor = pads({ need: "disco:160", count: "unidad" });
  const plainCard = { ...card, proof: [] };
  const sizes = listing({
    title: "Rotor de freno 140 160 180 203",
    variants: [
      { sku_id: "a", variant: "180mm", price: 6000, stock: 9 },
      { sku_id: "b", variant: "160mm", price: 6000, stock: 9 },
    ],
  });
  const said = { fits: "yes" as const, units: 1, says: null, why: null };
  assertEquals(checkOption(rotor, plainCard, sizes, sizes.variants[0], said), {
    fits: "no",
    why: "medida",
  });
  assertEquals(checkOption(rotor, plainCard, sizes, sizes.variants[1], said).fits, "yes");
});

Deno.test("una cita que no está escrita o una cuenta que no calza bajan a duda", () => {
  const one = listing();
  const check = (says: string, units: number) =>
    checkOption(pads(), card, one, one.variants[1], { fits: "yes", units, says, why: null });
  assertEquals(check("sinterizada KoolStop D625", 10), { fits: "doubt", why: "prueba" });
  assertEquals(check("B01S", 4), { fits: "doubt", why: "cantidad" });
  assertEquals(check("B01S", 10).fits, "yes");
});

Deno.test("una publicación sin nada que sirva queda mirada, con su motivo", () => {
  const { options } = readJudged(
    judged([], { why: "es para SRAM Level" }),
    pads(),
    card,
    [{ listing: listing(), seen: "x" }],
  );
  assertEquals(options.map((option) => [option.sku_id, option.fits, option.why]), [
    ["", "no", "es para SRAM Level"],
  ]);
});

Deno.test("se abre lo que más se vende y nombra lo que decide; la de siempre va primero", () => {
  const ids = pickForConcept(
    [
      [
        row("900", "Cubre manillas de silicona", "5,000+"),
        row("222", "BUCKLOS pastillas B01S", "5,000+"),
        row("333", "Pastillas B01S resina", "60"),
        row("444", "Pastillas B01S resina", "3"),
        row("555", "Pastillas B01S resina", "800", "71.0"),
      ],
      [row("222", "BUCKLOS pastillas B01S", "5,000+"), row("111", "ZTTO 4 pares", "108")],
    ],
    pads(),
    card,
  );
  // Con tres ventas o una de cada cuatro mal evaluadas no se abre.
  assertEquals(ids, ["111", "222", "900", "333"]);
});

Deno.test("de lo que se parece, también entran las más baratas", () => {
  const many = Array.from({ length: 20 }, (_, at) => ({
    ...row(`${1000 + at}`, "Pastillas B01S resina", `${900 - at * 30}`),
    target_sale_price: at === 9 ? "900" : "5000",
  }));
  const ids = pickForConcept([many], pads({ usual: null }), card);
  assertEquals(ids.length, 12);
  // La novena en ventas no alcanzaba; por precio sí.
  assert(ids.includes("1009"));
});

Deno.test("la ficha la escribe Claude con la guía de calces de esa pieza", () => {
  assert(guideFor("pastillas:b01").includes("B01S"));
  assertEquals(guideFor("luz:delantera"), "");
  const sent = JSON.stringify(cardRequest(pads()));
  assert(sent.includes("Guía de calces"));
  assert(sent.includes("decide si calza"));
  assertEquals(readCard({ words: ["x"], must: [] }), null);
});

Deno.test("lo que el taller ya decidió llega a las dos preguntas", () => {
  const concept = pads({ lessons: ["No comprar Xtop"] });
  assert(JSON.stringify(cardRequest(concept)).includes("No comprar Xtop"));
  assert(JSON.stringify(judgeRequest(concept, card, [listing()], null, [null])).includes("Xtop"));
});

function shop(writeCard: boolean) {
  const asked: [string, Record<string, string>][] = [];
  const envelope = (id: string, brand: string) => ({
    rsp_code: "200",
    result: {
      ae_item_base_info_dto: {
        subject: `${brand} pastillas B01S`,
        avg_evaluation_rating: "4.8",
        evaluation_count: "300",
        sales_count: "1000+",
        product_status_type: "onSelling",
      },
      ae_store_info: {
        store_id: `t${id}`,
        store_name: `${brand} Store`,
        item_as_described_rating: "4.8",
        shipping_speed_rating: "4.7",
      },
      ae_item_properties: {
        ae_item_property: [{ attr_name: "Nombre de la marca", attr_value: brand }, {
          attr_name: "Choice",
          attr_value: "yes",
        }],
      },
      ae_item_sku_info_dtos: {
        ae_item_sku_info_d_t_o: [{
          sku_id: `${id}01`,
          offer_sale_price: "12000",
          sku_price: "12500",
          price_include_tax: false,
          currency_code: "CLP",
          sku_available_stock: 30,
          ae_sku_property_dtos: {
            ae_sku_property_d_t_o: [{
              sku_property_name: "Color",
              property_value_definition_name: "Resin 10Pairs",
            }],
          },
        }],
      },
    },
  });
  let turn = 0;
  const deps: Parameters<typeof searchConcept>[1] = {
    place: { country: "CL", currency: "CLP", language: "es_ES" },
    photo: () => Promise.resolve(null),
    ask: (method, params) => {
      asked.push([method, params]);
      if (method === "aliexpress.ds.text.search") {
        return Promise.resolve({
          data: {
            products: {
              selection_search_product: [{
                itemId: "222",
                title: "BUCKLOS pastillas B01S",
                orders: "5,000+",
                evaluateRate: "95.0",
                targetSalePrice: "2633",
                targetOriginalPriceCurrency: "CLP",
              }],
            },
          },
        });
      }
      if (method === "aliexpress.ds.product.get") {
        return Promise.resolve(
          envelope(params.product_id, params.product_id === "111" ? "ZTTO" : "BUCKLOS"),
        );
      }
      return Promise.resolve({
        result: {
          success: true,
          delivery_options: {
            delivery_option_d_t_o: [{
              code: "CAINIAO_FULFILLMENT_STD",
              company: "AliExpress Selection Standard",
              shipping_fee_cent: "2700",
              shipping_fee_currency: "CLP",
              mayHavePFS: true,
              free_shipping_threshold: "9000",
              min_delivery_days: 9,
              max_delivery_days: 14,
            }],
          },
        },
      });
    },
    claude: () => {
      turn += 1;
      return Promise.resolve(
        writeCard && turn === 1 ? reply(card) : reply({
          listings: [1, 2].map((at) => ({
            listing: at,
            brand: at === 1 ? "ZTTO" : "BUCKLOS",
            grade_why: "cumple",
            why: "",
            grade: 3,
            variants: [line({ variant: 1, same_as: at })],
          })),
        }),
      );
    },
  };
  return { asked, deps };
}

Deno.test("la búsqueda entera: escribe la ficha, compara y cotiza con envío", async () => {
  const { asked, deps } = shop(true);
  const found = await searchConcept(pads({ card: null }), deps);
  assertEquals(found.error, null);
  assertEquals(found.card, card);
  assertEquals(found.looked, 2);
  assertEquals(found.options.map((option) => [option.item_id, option.fits, option.product_id]), [
    ["111", "yes", "p-ztto"],
    ["222", "yes", "p-bucklos"],
  ]);
  const quote = found.quotes.find((entry) => entry.item_id === "222")!;
  assertEquals([quote.packs, quote.price, quote.shipping, quote.free_over], [1, 12000, 2700, 9000]);
  assertEquals([quote.choice, quote.described, quote.reviews], [true, 4.8, 300]);
  // Sin la rama de ciclismo la búsqueda devuelve primero avisos.
  assert(
    asked.filter(([method]) => method === "aliexpress.ds.text.search")
      .every(([, params]) => params.categoryId === "200003500"),
  );
});

Deno.test("sólo se vuelve a juzgar si cambia la caja", async () => {
  const { deps } = shop(false);
  const review = async (count: string, judged: Concept["judged"] = []) => {
    const found = await searchConcept(pads({ count, judged }), deps);
    assertEquals(found.error, null);
    return found.options.map(({ item_id, seen }) => ({ item_id, seen }));
  };
  const pieces = await review("unidad");
  assertEquals(pieces.length, 2);
  assertEquals(await review("par", pieces), []);
  const boxes = await review("caja de 100", pieces);
  assertEquals(boxes.length, 2);
  assertEquals(await review("caja de 100", boxes), []);
  assertEquals((await review("caja de 50", boxes)).length, 2);
});

Deno.test("de lo que manda la base se lee sólo lo que se entiende", () => {
  assertEquals(parseConcepts([{ need: "x" }, null, 3]), []);
  const [read] = parseConcepts([{
    need: "disco:160",
    label: "Disco de 160 mm",
    units: 4,
    facts: [{ label: "Medida", value: "160", unit: "mm", decisive: true }, { label: "Sin valor" }],
    differs: [{ label: "Color", readings: [{ value: "Negro" }] }],
    sells: [{ product_id: "p", name: "Disco", grade: 3 }],
    card: { words: ["160mm rotor"], must: ["160 mm"], proof: [], avoid: [] },
  }]);
  assertEquals(read.facts, [{ label: "Medida", value: "160", unit: "mm", decisive: true }]);
  assertEquals(read.differs, [{ label: "Color", values: ["Negro"] }]);
  assertEquals(read.card?.words, ["160mm rotor"]);
  assertEquals(read.usual, null);
});

Deno.test("una opción que nombra otra medida no calza, aunque ninguna diga la que se busca", () => {
  const only = listing({
    title: "Rotor de freno 160 180 203",
    variants: [
      { sku_id: "a", variant: "180mm", price: 6000, stock: 9 },
      { sku_id: "b", variant: "Negro 120g", price: 6000, stock: 9 },
    ],
  });
  const claimed = { fits: "yes" as const, units: 1, says: null, why: null };
  const rotor = pads({ need: "disco:160", count: "unidad" });
  const open = { ...card, proof: [] };
  assertEquals(checkOption(rotor, open, only, only.variants[0], claimed).fits, "no");
  assertEquals(checkOption(rotor, open, only, only.variants[1], claimed).fits, "yes");
  const hub = (variant: string) =>
    checkOption(
      pads({ need: "maza:trasera:cassette:32:disco", count: "unidad" }),
      open,
      listing({ title: "Maza 32/36", variants: [{ sku_id: "a", variant, price: 1, stock: 9 }] }),
      { sku_id: "a", variant, price: 1, stock: 9 },
      claimed,
    ).fits;
  assertEquals([hub("36H negra"), hub("32H 135x10"), hub("Negra 135x10")], ["no", "yes", "yes"]);
  const clamp = listing({
    title: "Collarín",
    variants: [{ sku_id: "a", variant: "31,8mm", price: 1, stock: 9 }],
  });
  assertEquals(
    checkOption(
      pads({ need: "collerin:28.6", count: "unidad" }),
      open,
      clamp,
      clamp.variants[0],
      claimed,
    ).fits,
    "no",
  );
});

const said = (variant: Record<string, unknown>, over: Record<string, unknown> = {}) => ({
  stop_reason: "end_turn",
  content: [{
    type: "text",
    text: JSON.stringify({
      listings: [{
        listing: 1,
        brand: "BUCKLOS",
        grade_why: "",
        why: "",
        grade: 3,
        variants: [{
          variant: 1,
          says: "",
          material: "resina",
          why: "",
          units: 4,
          same_as: 0,
          fits: "yes",
          ...variant,
        }],
        ...over,
      }],
    }),
  }],
});

Deno.test("cuántas trae una que ya se compró lo sabe el taller, no la lectura", () => {
  const concept = pads({ known: [{ item_id: "222", sku_id: "s4", units: 4 }] });
  const read = readJudged(said({ units: 1 }), concept, card, [{ listing: listing(), seen: "x" }]);
  assertEquals(read.options.map((option) => [option.units, option.fits]), [[4, "yes"]]);
});

Deno.test("si una variante conocida declara otra cantidad, hay que revisarla", () => {
  const concept = pads({ known: [{ item_id: "222", sku_id: "s10", units: 4 }] });
  for (const units of [4, 10]) {
    const read = readJudged(said({ variant: 2, units }), concept, card, [{
      listing: listing(),
      seen: "x",
    }]);
    assertEquals(read.options.map((o) => [o.units, o.fits, o.why]), [[4, "doubt", "cantidad"]]);
  }
});

Deno.test("sin marca no es el producto de otra marca, y cada producto trae su nota", () => {
  const nobody = readJudged(said({ same_as: 2 }, { brand: "" }), pads(), card, [
    { listing: listing(), seen: "x" },
  ]);
  assertEquals([nobody.options[0].brand, nobody.options[0].product_id], [null, null]);
  const two = pads({
    sells: [
      { ...pads().sells[1], product_id: "bueno", grade: 5 },
      { ...pads().sells[1], product_id: "malo", grade: 2 },
    ],
  });
  const second = readJudged(said({ same_as: 2 }), two, card, [{ listing: listing(), seen: "x" }]);
  assertEquals([second.options[0].product_id, second.options[0].grade], ["malo", 2]);
});
