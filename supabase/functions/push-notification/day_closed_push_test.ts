import { assertEquals } from "jsr:@std/assert@1";
import { buildDayClosedPush } from "./day_closed_push.ts";

const now = new Date("2026-12-19T21:40:00Z");
const notice = {
  id: "notice",
  tenant_id: "workshop",
  type: "day_closed",
  recipient_user_id: "owner",
  data: { day: "2026-12-19", waiting: ["private"] },
  occurred_at: "2026-12-19T21:38:00Z",
  route: "/accounting/cash/day-close?day=2026-12-19",
  title: "Cerró el sábado · sin cobros",
  body: "Todo contestado.",
};
for (
  const [title, body] of [
    [notice.title, notice.body],
    ["Cerró el sábado · $900", "1 entrega. Quedó 1 cliente sin respuesta."],
    [
      "Cerró el sábado · $800",
      "3 entregas. Quedaron 4 clientes sin respuesta y la caja sin contar.",
    ],
  ]
) {
  Deno.test("El teléfono conserva las palabras de la campana · " + body, () => {
    const push = buildDayClosedPush({ ...notice, title, body }, now)!;
    assertEquals(push.title, title);
    assertEquals(push.body, body);
    assertEquals(push.route, notice.route);
    assertEquals(push.tag, "day-closed-notice");
    assertEquals(push.data, {
      kind: "day_closed",
      notice_id: notice.id,
      scope: "owner:workshop",
      day: notice.data.day,
      route: notice.route,
      title,
      body,
    });
  });
}
Deno.test("Sin destinatario, fuera de hora o sin una ruta del día no se envía", () => {
  for (
    const changes of [
      { recipient_user_id: null },
      { tenant_id: null },
      { type: "cash_counted" },
      { title: "" },
      { body: null },
      { occurred_at: null },
      { occurred_at: "2026-12-19T21:10:00Z" },
      { occurred_at: "2026-12-19T21:46:00Z" },
      { data: { day: "2026-12-18" } },
      { route: "/chat" },
    ]
  ) assertEquals(buildDayClosedPush({ ...notice, ...changes }, now), null);
});
