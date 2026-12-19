import { assertEquals, assertStringIncludes, assertThrows } from "jsr:@std/assert@1";
import type { AgentAuthority } from "./contracts.ts";
import { workshopBoardResult } from "./workshop_board.ts";
import { batch, board, workshopBoardFixture } from "./workshop_board_fixture.ts";

const authority: AgentAuthority = {
  userId: "11111111-1111-4111-8111-111111111111",
  tenantId: "22222222-2222-4222-8222-222222222222",
  role: "mechanic",
  permissions: {},
  capabilities: ["ai.read.operational"],
  authorityFingerprint: "a".repeat(64),
};

Deno.test("las cinco lecturas conservan las condiciones del tablero aunque su propia selección sea distinta", () => {
  const cases = {
    get_business_snapshot: [{
      source: "workshop_jobs",
      sourceStatus: "success",
      activeCount: 7,
      budgetCount: 6,
    }],
    analyze_business_result: [{ quotesAwaiting: 2 }, { quotesAwaiting: null }],
    list_today: [],
    search_workshop_jobs: [{ jobNumber: "DEMO-A" }],
    get_workshop_job_context: [{ jobNumber: "DEMO-D" }, { jobNumber: "DEMO-D" }],
  };
  for (const [name, items] of Object.entries(cases)) {
    const original = { authorityTenantId: authority.tenantId, items };
    const result = workshopBoardResult(name, { ...original, workshopBoard: board }, authority);
    assertEquals(result.envelope, original);
    const { scope, ...visible } = result.workshopBoard!;
    assertEquals(visible, board);
    assertStringIncludes(String(scope), "por armar");
    assertStringIncludes(String(scope), "por enviar");
    assertStringIncludes(String(scope), "por reenviar");
    assertStringIncludes(String(scope), "espera al cliente");
  }
});

Deno.test("un folio recortado no cambia el total y una franja caída no cambia la tabla", () => {
  for (const activeCount of [0, 123]) {
    const raw = {
      authorityTenantId: authority.tenantId,
      items: [{ sourceStatus: "unavailable", activeCount: null }],
      workshopBoard: workshopBoardFixture(activeCount),
    };
    const { workshopBoard } = workshopBoardResult("get_business_snapshot", raw, authority);
    assertEquals(workshopBoard?.activeCount, activeCount);
    assertEquals(workshopBoard?.byStep, raw.workshopBoard.byStep);
    assertStringIncludes(String(workshopBoard?.scope), "count es completo");
  }
});

Deno.test("rechaza recuentos contradictorios, campos extra y datos no aptos para mostrar", () => {
  const base = { authorityTenantId: authority.tenantId, items: [] };
  const inspect = (workshopBoard: unknown) =>
    workshopBoardResult("list_today", { ...base, workshopBoard }, authority);
  const tooMany = Array.from({ length: 65 }, (_, i) => "DEMO-" + i);
  const large = Array.from({ length: 64 }, (_, i) => String(i) + "a".repeat(77));
  for (
    const value of [
      null,
      undefined,
      { ...board, entityId: authority.userId },
      { ...board, activeCount: 8 },
      {
        ...board,
        byStep: [{ step: "dos", ...batch("DEMO-A") }, { step: "dos", count: 6, jobNumbers: [] }],
      },
      {
        ...board,
        byStep: [{ step: "uno", ...batch("DEMO-A") }, {
          step: "dos",
          count: 6,
          jobNumbers: ["DEMO-A"],
        }],
      },
      { ...board, byStep: [{ step: "ó".repeat(61), count: 7, jobNumbers: [] }] },
      { ...board, waitingPart: { ...batch(), other: "x" } },
      { ...board, needsDiagnosis: batch("DEMO-H") },
      { ...board, needsQuote: { count: 0, jobNumbers: ["DEMO-A"] } },
      { ...board, quoteNotSent: { count: 2.5, jobNumbers: [] } },
      { ...board, waitingApproval: { count: -1, jobNumbers: [] } },
      { ...board, quoteChangedSinceSent: batch("DEMO-D", "DEMO-D") },
      { ...board, waitingApproval: batch("DEMO-D") },
      { ...board, waitingApproval: { count: 7, jobNumbers: [] } },
      { ...workshopBoardFixture(2), needsDiagnosis: batch(authority.userId) },
      { ...workshopBoardFixture(2), needsDiagnosis: batch("ó".repeat(41)) },
      { ...workshopBoardFixture(2), needsDiagnosis: batch("DEMO-1\nDEMO-2") },
      { ...workshopBoardFixture(100), needsDiagnosis: batch(...tooMany) },
      {
        ...workshopBoardFixture(200),
        needsDiagnosis: batch(...large),
        needsQuote: batch(...large),
      },
    ]
  ) assertThrows(() => inspect(value));
  const raw = { ...base, workshopBoard: board };
  assertThrows(() =>
    workshopBoardResult("get_business_snapshot", { ...raw, items: [{ activeCount: 6 }] }, authority)
  );
  assertThrows(() =>
    workshopBoardResult(
      "analyze_business_result",
      { ...raw, items: [{ quotesAwaiting: 6 }] },
      authority,
    )
  );
});

Deno.test("la tabla es sólo del taller, con permiso operativo, y no se agrega a herramientas ajenas", () => {
  const raw = { authorityTenantId: authority.tenantId, items: [], workshopBoard: board };
  assertThrows(() =>
    workshopBoardResult("list_today", raw, { ...authority, tenantId: authority.userId })
  );
  assertThrows(() =>
    workshopBoardResult("list_today", raw, { ...authority, capabilities: ["ai.read.accounting"] })
  );
  assertEquals(workshopBoardResult("search_inventory", raw, authority), { envelope: raw });
});
