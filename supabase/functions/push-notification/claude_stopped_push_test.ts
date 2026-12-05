import { assertEquals } from "jsr:@std/assert@1";
import { buildClaudeStoppedPush, claudeStoppedNoticeIsNews } from "./claude_stopped_push.ts";

const now = new Date("2026-12-20T15:00:00Z");
const row = {
  id: "00000000-0000-4000-8000-000000000001",
  tenant_id: "00000000-0000-4000-8000-000000000002",
  type: "claude_stopped",
  title: "Claude se detuvo: el ERP llegó a su tope del mes",
  body: "El asistente, la revisión de los chats y las tareas con IA del ERP no contestan\nhasta el 31 dic a las 21:00.",
  route: "/taller/claude",
  recipient_user_id: "00000000-0000-4000-8000-000000000003",
  data: { stop: "spend_limit_reached" },
  created_at: "2026-12-20T14:59:00Z",
};

Deno.test("a fresh notice for the owner rings, an old or unaddressed one does not", () => {
  assertEquals(claudeStoppedNoticeIsNews(row, now), true);
  assertEquals(claudeStoppedNoticeIsNews({ ...row, created_at: "2026-12-20T13:00:00Z" }, now), false);
  assertEquals(claudeStoppedNoticeIsNews({ ...row, recipient_user_id: null }, now), false);
  assertEquals(claudeStoppedNoticeIsNews({ ...row, type: "problem_report_resolved" }, now), false);
});

Deno.test("the alert says the notice's own words and opens the Claude page", () => {
  const push = buildClaudeStoppedPush(row)!;
  assertEquals(push.title, row.title);
  assertEquals(push.body.includes("\n"), false);
  assertEquals(push.route, "/taller/claude");
  assertEquals(push.tag, "claude-stopped-spend_limit_reached");
  assertEquals(push.data.stop, "spend_limit_reached");
  assertEquals(buildClaudeStoppedPush({ ...row, title: "" }), null);
  assertEquals(buildClaudeStoppedPush({ ...row, data: null })!.tag, "claude-stopped-credit_exhausted");
});
