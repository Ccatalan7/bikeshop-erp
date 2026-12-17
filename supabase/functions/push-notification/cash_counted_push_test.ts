import { assertEquals } from "jsr:@std/assert@1";
import { buildCashCountedPush, cashCountedNoticeIsNews } from "./cash_counted_push.ts";

const now = new Date("2026-12-20T22:40:00Z");
const row = {
  id: "00000000-0000-4000-8000-000000000001",
  tenant_id: "00000000-0000-4000-8000-000000000002",
  type: "cash_counted",
  title: "Caja contada · $50.000",
  body: "Cuadra · 2 cosas anotadas\nMesón Prueba",
  route: "/accounting/cash",
  recipient_user_id: "00000000-0000-4000-8000-000000000003",
  data: { counted: 50000, difference: 0 },
  created_at: "2026-12-20T22:38:00Z",
  occurred_at: "2026-12-20T22:38:00Z",
};

Deno.test("a fresh count for one person rings, an old or unaddressed one does not", () => {
  assertEquals(cashCountedNoticeIsNews(row, now), true);
  assertEquals(cashCountedNoticeIsNews({ ...row, occurred_at: "2026-12-20T20:00:00Z" }, now), false);
  assertEquals(cashCountedNoticeIsNews({ ...row, recipient_user_id: null }, now), false);
  assertEquals(cashCountedNoticeIsNews({ ...row, type: "claude_stopped" }, now), false);
});

Deno.test("counting again rings although the notice was born an hour before", () => {
  assertEquals(cashCountedNoticeIsNews({ ...row, created_at: "2026-12-20T21:30:00Z" }, now), true);
  assertEquals(cashCountedNoticeIsNews({ ...row, occurred_at: null }, now), true);
});

Deno.test("the alert says the notice's own words, opens the cash page and replaces the last one", () => {
  const push = buildCashCountedPush(row)!;
  assertEquals(push.title, row.title);
  assertEquals(push.body.includes("\n"), false);
  assertEquals(push.route, "/accounting/cash");
  assertEquals(push.tag, "cash-counted");
  assertEquals(buildCashCountedPush({ ...row, title: " " }), null);
});
