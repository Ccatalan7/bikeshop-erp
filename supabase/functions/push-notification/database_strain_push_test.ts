import {
  buildDatabaseStrainPush,
  DATABASE_STRAIN_ALERT_FRESH_MS,
  databaseStrainNoticeIsNews,
} from "./database_strain_push.ts";

function equal<T>(actual: T, expected: T, message: string) {
  if (actual !== expected) {
    throw new Error(`${message}: expected ${expected}, got ${actual}`);
  }
}

const now = new Date("2026-12-03T21:10:00Z");
const notice = {
  id: "9d000000-0000-4000-8000-000000000001",
  tenant_id: "9d000000-0000-4000-8000-0000000000aa",
  type: "database_strain",
  title: "La base de datos está lenta",
  body:
    "En los últimos 10 minutos, 76 de 84 tareas automáticas partieron tarde o no partieron.",
  recipient_user_id: "9d000000-0000-4000-8000-0000000000bb",
  created_at: "2026-12-03T21:05:10Z",
};

Deno.test("a strain notice written just now is news", () => {
  equal(databaseStrainNoticeIsNews(notice, now), true, "fresh notice");
});

Deno.test("another kind of notice never rings as a strained database", () => {
  equal(
    databaseStrainNoticeIsNews({ ...notice, type: "online_order_paid" }, now),
    false,
    "other type",
  );
  equal(
    databaseStrainNoticeIsNews({ ...notice, type: null }, now),
    false,
    "no type",
  );
});

Deno.test("an old notice is not news: a restore or a late request", () => {
  const old = new Date(
    Date.parse(notice.created_at) + DATABASE_STRAIN_ALERT_FRESH_MS + 1000,
  );
  equal(databaseStrainNoticeIsNews(notice, old), false, "past the window");
  equal(
    databaseStrainNoticeIsNews({ ...notice, created_at: null }, now),
    false,
    "no date",
  );
  equal(
    databaseStrainNoticeIsNews({ ...notice, created_at: "ayer" }, now),
    false,
    "unreadable date",
  );
});

Deno.test("a notice from a clock a little ahead is still now", () => {
  equal(
    databaseStrainNoticeIsNews(
      { ...notice, created_at: "2026-12-03T21:12:00Z" },
      now,
    ),
    true,
    "two minutes ahead",
  );
  equal(
    databaseStrainNoticeIsNews(
      { ...notice, created_at: "2026-12-03T21:30:00Z" },
      now,
    ),
    false,
    "twenty minutes ahead",
  );
});

Deno.test("the phone says what the notice says", () => {
  const push = buildDatabaseStrainPush(notice);
  if (push == null) throw new Error("expected a push");
  equal(push.title, "La base de datos está lenta", "title");
  equal(push.body, notice.body, "body");
  equal(push.route, "/", "it opens the ERP, not a module");
  equal(push.data.kind, "database_strain", "kind");
  equal(push.data.notice_id, notice.id, "notice id");
});

Deno.test("every strain alert shares one tag, so a later one replaces it", () => {
  const first = buildDatabaseStrainPush(notice);
  const later = buildDatabaseStrainPush({
    ...notice,
    id: "9d000000-0000-4000-8000-000000000002",
  });
  equal(first?.tag, "database-strain", "tag");
  equal(later?.tag, first?.tag, "same tag");
});

Deno.test("a notice without a title rings nothing", () => {
  equal(buildDatabaseStrainPush({ ...notice, title: "  " }), null, "blank");
  equal(buildDatabaseStrainPush({ ...notice, title: null }), null, "missing");
});

Deno.test("line breaks and long text do not reach the phone", () => {
  const push = buildDatabaseStrainPush({
    ...notice,
    title: "La base\nestá lenta",
    body: "x".repeat(500),
  });
  equal(push?.title, "La base está lenta", "title on one line");
  equal(push?.body.length, 240, "body cut");
});
