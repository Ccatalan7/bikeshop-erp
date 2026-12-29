import { assertEquals } from "jsr:@std/assert@1";
import {
  buildPhoneHandoffPush,
  type PhoneHandoffRow,
} from "./phone_handoff_push.ts";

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

Deno.test("con un celular vinculado va a ése, y se abre sola sólo si lo aceptó", () => {
  const free = buildPhoneHandoffPush(row, now)!;
  assertEquals([free.deviceKey, free.opens], [null, false]);
  const link = { phone_key: "celular", opens: false, ended_at: null };
  const linked = buildPhoneHandoffPush({ ...row, link }, now)!;
  assertEquals([linked.deviceKey, linked.opens], ["celular", false]);
  assertEquals(linked.data, free.data);
  const alone = buildPhoneHandoffPush(
    { ...row, link: { ...link, opens: true } },
    now,
  )!;
  assertEquals(alone.opens, true);
  // Android recibe sólo datos: la app dibuja la notificación con ellos.
  assertEquals(
    [alone.data.opens, alone.data.tag, alone.data.title, alone.data.body],
    ["1", alone.tag, alone.title, alone.body],
  );
  // Se desvinculó entre que se mandó y que salió: suena como siempre.
  const ended = { ...link, opens: true, ended_at: "2026-12-22T14:59:59Z" };
  assertEquals(buildPhoneHandoffPush({ ...row, link: ended }, now), free);
});

Deno.test("un celular vinculado desde su navegador suena por la persona", () => {
  const link = {
    phone_key: "safari",
    opens: false,
    ended_at: null,
    in_browser: true,
  };
  const push = buildPhoneHandoffPush({ ...row, link }, now)!;
  assertEquals([push.deviceKey, push.opens], [null, false]);
  assertEquals(push.route, `/taller/bicicletas/celular/${row.id}`);
});
