import { assert, assertEquals } from "jsr:@std/assert@1";
import type { CashCountedNoticeRow } from "./cash_counted_push.ts";
import {
  buildShopAccountPush,
  buildShopSignInPush,
  type ShopSignInRow,
} from "./shop_sign_in_push.ts";

const row: ShopSignInRow = {
  id: "5e550000-0000-4000-8000-0000000000a1",
  tenant_id: "taller",
  user_id: "persona",
  kind: "enter",
  computer: "Mac del mesón",
  live: true,
  clock: "10:43",
  devices: [],
};

Deno.test("dice qué equipo y a qué hora, y abre su confirmación", () => {
  const push = buildShopSignInPush(row)!;
  assertEquals(push.title, "Entrar en el computador");
  assertEquals(push.body, "Mac del mesón · 10:43");
  assertEquals(push.route, `/settings/entrar/${row.id}`);
  assertEquals(push.data.kind, "shop_sign_in");
  assertEquals(push.data.route, push.route);
  assertEquals(
    buildShopSignInPush({ ...row, kind: "confirm" })!.title,
    "Confirmar en el computador",
  );
});

Deno.test("el número no viaja en el aviso, aunque alguien lo sume a la fila", () => {
  const push = buildShopSignInPush(
    { ...row, number: 47, choices: [12, 47, 83] } as ShopSignInRow,
  )!;
  assert(!/47|12|83|numero|number|choices/.test(JSON.stringify(push)));
});

Deno.test("no suena por uno que ya no espera", () => {
  assertEquals(buildShopSignInPush({ ...row, live: false }), null);
  assertEquals(buildShopSignInPush(null), null);
});

Deno.test("uno nuevo reemplaza al de esa persona, no al de otra", () => {
  const again = buildShopSignInPush({ ...row, id: "otro" })!;
  assertEquals(again.tag, buildShopSignInPush(row)!.tag);
  assert(
    again.tag !== buildShopSignInPush({ ...row, user_id: "otra" })!.tag,
  );
});

const now = new Date("2026-12-29T18:00:00Z");
const notice = {
  id: "aviso",
  tenant_id: "taller",
  type: "shop_computer_kept",
  title: "Mac del mesón abierto con tu cuenta",
  body: "Sin confirmar en el teléfono",
  route: "/settings/profile",
  recipient_user_id: "persona",
  occurred_at: "2026-12-29T17:59:50Z",
} as CashCountedNoticeRow;

Deno.test("lo que pasó con su cuenta le suena a su dueña, con las palabras del aviso", () => {
  const push = buildShopAccountPush(notice, now)!;
  assertEquals([push.title, push.body, push.route], [
    notice.title,
    notice.body,
    notice.route,
  ]);
  for (
    const other of [
      { type: "day_closed" },
      { recipient_user_id: null },
      { route: "/dashboard" },
      { title: " " },
      { occurred_at: "2026-12-29T17:00:00Z" },
      { occurred_at: "nada" },
    ]
  ) {
    assertEquals(
      buildShopAccountPush(
        { ...notice, ...other } as CashCountedNoticeRow,
        now,
      ),
      null,
      JSON.stringify(other),
    );
  }
});
