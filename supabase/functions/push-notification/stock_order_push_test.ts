import { assertEquals } from "jsr:@std/assert@1";
import { buildStockOrderPush } from "./stock_order_push.ts";

const now = new Date("2026-12-29T14:35:00Z");
const route = "/purchases/cart/0de50000-0000-4000-8000-000000000021";
const notice = {
  id: "notice",
  tenant_id: "workshop",
  type: "stock_order_ready",
  recipient_user_id: null,
  data: { supplier_id: "0de50000-0000-4000-8000-000000000021" },
  occurred_at: "2026-12-29T14:34:00Z",
  route,
  title: "Toca pedir a AliExpress · $5.000",
  body: "2 cosas en el carro: Pastillas ×4, Maza ×2. Última compra hace 46 días.",
};

Deno.test("El teléfono dice lo mismo que la campana y abre ese carro", () => {
  assertEquals(buildStockOrderPush(notice, now), {
    title: notice.title,
    body: notice.body,
    route,
    tag: "stock-order-0de50000-0000-4000-8000-000000000021",
    data: {
      kind: "stock_order_ready",
      notice_id: "notice",
      route,
      title: notice.title,
      body: notice.body,
    },
  });
});

Deno.test("Viejo, sin título o hacia otra parte, no suena", () => {
  for (
    const changes of [
      { type: "day_closed" },
      { tenant_id: null },
      { title: " " },
      { occurred_at: null },
      { occurred_at: "2026-12-29T14:04:00Z" },
      { occurred_at: "2026-12-29T14:41:00Z" },
      { route: "/purchases/cart/otro" },
      { route: "https://example.invalid/purchases/cart" },
      { route: null },
    ]
  ) assertEquals(buildStockOrderPush({ ...notice, ...changes }, now), null);
});
