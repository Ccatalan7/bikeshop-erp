import { assertEquals } from "jsr:@std/assert@1";
import { buildPhoneHandoffPush, type PhoneHandoffRow } from "./phone_handoff_push.ts";

const now = new Date("2026-12-22T15:00:00Z");
const row: PhoneHandoffRow = {
  id: "b1e30000-0000-4000-8000-000000000071",
  tenant_id: "t",
  to_user: "u",
  kind: "bike_photo",
  bike_id: "bici",
  job_bike_id: null,
  state: "sent",
  created_at: "2026-12-22T14:59:58Z",
  customer: { name: "Camila\n Rojas " },
};

Deno.test("dice qué tarea es, de quién, y abre la suya", () => {
  const push = buildPhoneHandoffPush(row, now)!;
  assertEquals(push.title, "Foto de la bici · Camila Rojas");
  assertEquals(push.route, `/taller/bicicletas/celular/${row.id}`);
  assertEquals(push.data.route, push.route);
  assertEquals(push.data.kind, "phone_handoff");
  assertEquals(
    buildPhoneHandoffPush(
      { ...row, kind: "quick_review", customer: null },
      now,
    )!.title,
    "Diagnóstico rápido",
  );
});

Deno.test("enviarla de nuevo reemplaza la que ya está en el teléfono", () => {
  const again = { ...row, id: "b1e30000-0000-4000-8000-000000000072" };
  assertEquals(
    buildPhoneHandoffPush(again, now)!.tag,
    buildPhoneHandoffPush(row, now)!.tag,
  );
  assertEquals(
    buildPhoneHandoffPush({ ...row, bike_id: "otra" }, now)!.tag,
    "phone-handoff-otra",
  );
});

Deno.test("no suena por uno que ya se abrió, se trajo de vuelta o llegó tarde", () => {
  for (const state of ["open", "photo", "review", "done", "back"]) {
    assertEquals(buildPhoneHandoffPush({ ...row, state }, now), null);
  }
  assertEquals(
    buildPhoneHandoffPush({ ...row, created_at: "2026-12-22T14:50:00Z" }, now),
    null,
  );
  assertEquals(
    buildPhoneHandoffPush({ ...row, created_at: "nada" }, now),
    null,
  );
});
