import { assert, assertEquals, assertRejects, assertStringIncludes } from "jsr:@std/assert@1";
import {
  nameBoughtItems,
  namesRequest,
  type NamingDeps,
  parseNamesInput,
  readNames,
} from "./aliexpress_names.ts";

// Todo lo de aquí es inventado.
type Json = Record<string, unknown>;

const asked = {
  items: [
    {
      item_id: "1005000000000021",
      sku_id: "211",
      title: "Frenos  de bicicleta",
      name: "Hydraulic brake set",
      variant: "LF RR",
      photo: "https://ae01.alicdn.com/kf/a.jpg",
      price: 39000,
    },
    {
      item_id: "1005000000000022",
      sku_id: "",
      title: "Auriculares",
      name: "Headset",
      variant: null,
      photo: null,
      price: 7000,
    },
  ],
  catalog: [
    { id: "p1", name: "Freno Epsilon delantero", brand: "Epsilon" },
    { id: "p2", name: "Freno Epsilon trasero", brand: "Epsilon" },
    { id: "p3", name: "Juego de dirección 44/44", brand: "Zeta" },
  ],
  known: [{ title: "Pads", variant: "4 pares", parts: [{ name: "Pastilla", units: 4 }] }],
};
const input = parseNamesInput(asked)!;

function answer(items: Json[], stop = "end_turn"): Json {
  return { stop_reason: stop, content: [{ type: "text", text: JSON.stringify({ items }) }] };
}

Deno.test("el pedido lleva las fotos, la variante y el catálogo numerado", () => {
  const request = namesRequest(input, [{ media_type: "image/webp", data: "AAAA" }, null]);
  const system = (request.system as Json[])[0];
  assertStringIncludes(String(system.text), "1 | Freno Epsilon delantero\n2 |");
  assertStringIncludes(String(system.text), "3 | Juego de dirección 44/44 | Zeta");
  assertEquals(system.cache_control, { type: "ephemeral" });
  const content = (request.messages as Json[])[0].content as Json[];
  assertStringIncludes(String(content[0].text), "- Pads · 4 pares → 4 × Pastilla");
  assertEquals(
    content[1].text,
    "item 1\ntítulo: Frenos de bicicleta\nen inglés: Hydraulic brake set\nvariante comprada: LF RR\ncada paquete costó $39000",
  );
  assertEquals((content[2].source as Json).media_type, "image/webp");
  assertStringIncludes(String(content[3].text), "variante comprada: única");
  assertEquals(content.length, 4);
});

Deno.test("sin nada que reconocer no hay pregunta", () => {
  assertEquals(parseNamesInput(null), null);
  assertEquals(parseNamesInput({ ...asked, items: [] }), null);
  assertEquals(parseNamesInput({ ...asked, catalog: [] }), null);
});

Deno.test("vuelven los productos del catálogo, con cuántas trae cada paquete", () => {
  const { items, failure } = readNames(
    answer([
      {
        item: 2,
        name: "Juego de dirección Zeta 44/44",
        units: 1,
        products: [{ product: 3, units: 1 }],
        sure: false,
      },
      {
        item: 1,
        name: " Frenos  Epsilon ",
        units: 1,
        products: [{ product: 1, units: 1 }, { product: 2, units: 1 }],
        sure: true,
      },
    ]),
    input,
  );
  assertEquals(failure, null);
  assertEquals(items, [
    {
      item_id: "1005000000000021",
      sku_id: "211",
      name: "Frenos Epsilon",
      units: 1,
      sure: true,
      products: [{ id: "p1", units: 1 }, { id: "p2", units: 1 }],
    },
    {
      item_id: "1005000000000022",
      sku_id: null,
      name: "Juego de dirección Zeta 44/44",
      units: 1,
      sure: false,
      products: [{ id: "p3", units: 1 }],
    },
  ]);
});

Deno.test("un producto que no se mandó, repetido o sin cantidad no se adivina", () => {
  const products = [
    [{ product: 9, units: 1 }],
    [{ product: 1, units: 1 }, { product: 1, units: 2 }],
    [{ product: 1, units: 0 }],
    [],
  ];
  for (const said of products) {
    const [item] = readNames(
      answer([{ item: 1, name: "Freno", units: 2, products: said, sure: true }]),
      input,
    ).items;
    assertEquals([item.sure, item.products, item.units], [false, [], 2]);
  }
});

Deno.test("una respuesta cortada, vacía o ajena no guarda nada", () => {
  assertEquals(readNames(answer([], "end_turn"), input).failure, "respuesta_invalida");
  assertEquals(
    readNames({ stop_reason: "end_turn", content: [{ type: "text", text: "no" }] }, input).failure,
    "respuesta_invalida",
  );
  assert(readNames(answer([{ item: 1, name: "x" }], "max_tokens"), input).failure);
  assertEquals(
    readNames(answer([{ item: 7, name: "x", units: 1, products: [], sure: true }]), input).items,
    [],
  );
});

function deps(over: Partial<NamingDeps> = {}, data: unknown = asked) {
  const calls: [string, Json][] = [];
  const requests: Json[] = [];
  const all: NamingDeps = {
    model: "claude-prueba",
    rpc: (fn, args) => {
      calls.push([fn, args]);
      return Promise.resolve({
        data: fn === "aliexpress_items_to_name_internal" ? data : 1,
        error: null,
      });
    },
    ask: (request) => {
      requests.push(request);
      return Promise.resolve(
        answer([{ item: 1, name: "Freno", units: 1, products: [], sure: false }]),
      );
    },
    photo: () => Promise.resolve({ media_type: "image/jpeg", data: "AAAA" }),
    ...over,
  };
  return { all, calls, requests };
}

Deno.test("si no falta nada, no se le pregunta a Claude", async () => {
  const { all, calls, requests } = deps({}, null);
  assertEquals(await nameBoughtItems(all, "t1"), { asked: 0, named: 0, failure: null });
  assertEquals([calls.length, requests.length], [1, 0]);
});

Deno.test("lo reconocido se guarda con el modelo que lo dijo", async () => {
  const { all, calls } = deps();
  assertEquals(await nameBoughtItems(all, "t1"), { asked: 2, named: 1, failure: null });
  const [fn, args] = calls[1];
  assertEquals(fn, "save_aliexpress_item_names");
  assertEquals([args.p_tenant_id, args.p_model], ["t1", "claude-prueba"]);
  assertEquals((args.p_items as Json[]).length, 1);
});

Deno.test("una foto que no abre no deja a la compra sin reconocer", async () => {
  let turn = 0;
  const { all } = deps({
    ask: (request) => {
      const images = ((request.messages as Json[])[0].content as Json[])
        .filter((part) => part.type === "image").length;
      if (++turn === 1) {
        assertEquals(images, 1);
        return Promise.reject(Object.assign(new Error("image"), { status: 400 }));
      }
      assertEquals(images, 0);
      return Promise.resolve(
        answer([{ item: 1, name: "Freno", units: 1, products: [], sure: false }]),
      );
    },
  });
  assertEquals((await nameBoughtItems(all, "t1")).named, 1);
  assertEquals(turn, 2);

  const down = deps({
    ask: () => Promise.reject(Object.assign(new Error("caída"), { status: 529 })),
  });
  await assertRejects(() => nameBoughtItems(down.all, "t1"));
  assertEquals(down.calls.length, 1);
});
