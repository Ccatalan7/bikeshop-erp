import {
  buildProblemReportPush,
  problemReportNoticeIsNews,
  type ProblemReportNoticeRow,
} from "./problem_report_push.ts";

function assertEquals(
  actual: unknown,
  expected: unknown,
  message: string,
): void {
  if (JSON.stringify(actual) !== JSON.stringify(expected)) {
    throw new Error(
      `${message}: ${JSON.stringify(actual)} != ${JSON.stringify(expected)}`,
    );
  }
}

const reportId = "abababab-abab-4bab-8bab-abababababab";
const now = new Date("2026-12-05T01:00:00Z");
const row: ProblemReportNoticeRow = {
  id: "cdcdcdcd-cdcd-4dcd-8dcd-cdcdcdcdcdcd",
  tenant_id: "22222222-2222-4222-8222-222222222222",
  type: "problem_report_resolved",
  title: "Reporte 5 arreglado",
  body: "Nada pide la fecha de entrega — Listo: desde la 1.0.75…",
  route: `/reportes/${reportId}`,
  recipient_user_id: "33333333-3333-4333-8333-333333333333",
  created_at: "2026-12-05T00:58:00Z",
};

Deno.test("a closed report rings its own words and opens the report", () => {
  assertEquals(
    problemReportNoticeIsNews(row, now),
    true,
    "a fresh report notice is news",
  );
  const push = buildProblemReportPush(row);
  assertEquals(push?.title, "Reporte 5 arreglado", "the notice title");
  assertEquals(
    push?.route,
    `/reportes/${reportId}`,
    "the tap opens the report",
  );
  assertEquals(
    push?.tag,
    `problem-report-${reportId}`,
    "one report, one alert on the phone",
  );
});

Deno.test("old, unaddressed or foreign notices never ring", () => {
  assertEquals(
    problemReportNoticeIsNews(
      { ...row, created_at: "2026-12-04T20:00:00Z" },
      now,
    ),
    false,
    "an old notice is not news",
  );
  assertEquals(
    problemReportNoticeIsNews({ ...row, recipient_user_id: null }, now),
    false,
    "a report notice is always for one person",
  );
  assertEquals(
    problemReportNoticeIsNews({ ...row, type: "database_strain" }, now),
    false,
    "another kind of notice is not a report",
  );
  assertEquals(
    buildProblemReportPush({ ...row, route: "/settings" }),
    null,
    "a route that is not a report is refused",
  );
});
