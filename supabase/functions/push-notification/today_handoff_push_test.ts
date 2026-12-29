import { assertEquals } from "jsr:@std/assert@1";
import { buildTodayHandoffPush, TODAY_ROUTE } from "./today_handoff_push.ts";

const now = new Date("2026-12-29T17:04:00Z");
const notice = {
  id: "notice",
  tenant_id: "workshop",
  type: "today_handoff",
  recipient_user_id: "beto",
  data: { day: "2026-12-29", things: 5 },
  occurred_at: "2026-12-29T17:03:40Z",
  route: TODAY_ROUTE,
  title: "De Ana · 5 para hoy",
  body: "Bianchi, Estante, Giant negra y 2 más",
};

Deno.test("El teléfono dice lo mismo que la campana y abre «Hoy»", () => {
  assertEquals(buildTodayHandoffPush(notice, now), {
    title: notice.title,
    body: notice.body,
    route: TODAY_ROUTE,
    tag: "today-handoff-notice",
    data: {
      kind: "today_handoff",
      notice_id: "notice",
      route: TODAY_ROUTE,
      title: notice.title,
      body: notice.body,
    },
  });
});

Deno.test("Sin destinatario, viejo o con otra ruta no suena", () => {
  for (
    const changes of [
      { recipient_user_id: null },
      { tenant_id: null },
      { type: "stock_order_ready" },
      { title: " " },
      { occurred_at: null },
      { occurred_at: "2026-12-29T16:30:00Z" },
      { occurred_at: "2026-12-29T17:10:00Z" },
      { route: "/dashboard" },
      { route: "/accounting/cash" },
    ]
  ) assertEquals(buildTodayHandoffPush({ ...notice, ...changes }, now), null);
});
