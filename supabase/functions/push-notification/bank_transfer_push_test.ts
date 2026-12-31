import { assert, assertEquals, assertNotEquals } from "jsr:@std/assert@1";
import {
  type BankTransferRow,
  buildBankTransferPush,
  hasButtons,
  newButtonKey,
  routeForOlderApps,
} from "./bank_transfer_push.ts";

const row: BankTransferRow = {
  id: "5e550000-0000-4000-8000-0000000000b1",
  tenant_id: "taller",
  show: "confirm",
  amount: 45000,
  payer: "ANA PRUEBA NORTE",
  bank: "Banco del Sur",
  at: "2026-12-28T18:04:00Z",
  clock: "15:04",
  today: true,
  words: "Calza con PG-09001",
  sale: {
    id: "5e550000-0000-4000-8000-0000000000c1",
    label: "PG-09001",
    customer: "Ana Prueba Norte",
    draft: false,
  },
  sound: true,
  people: [{ user_id: "persona" }],
};

Deno.test("dice cuánto, quién y de qué trabajo", () => {
  const push = buildBankTransferPush(row)!;
  assertEquals(push.title, "Transferencia de $45.000");
  assertEquals(push.body, "ANA PRUEBA NORTE · PG-09001");
  assertEquals(push.data.detail, "Banco del Sur · 15:04");
  assertEquals(push.data.step, "confirm");
  assertEquals(push.data.sound, "1");
  assertEquals(push.route, "/sales/transferencias/" + row.id);
});

Deno.test("la de otro día dice cuál", () => {
  assertEquals(
    buildBankTransferPush({ ...row, today: false })!.data.detail,
    "Banco del Sur · 28/12 15:04",
  );
});

Deno.test("quien paga por otra persona se dice, y un borrador también", () => {
  assertEquals(
    buildBankTransferPush({ ...row, payer: "Luz Prueba Sur" })!.body,
    "Luz Prueba Sur · PG-09001 de Ana Prueba Norte",
  );
  assertEquals(
    buildBankTransferPush({ ...row, sale: { ...row.sale!, draft: true } })!
      .body,
    "ANA PRUEBA NORTE · PG-09001 · en borrador",
  );
});

Deno.test("sin una venta clara dice por qué, y no se ofrece confirmar", () => {
  const push = buildBankTransferPush({
    ...row,
    show: "review",
    words: "2 ventas por cobrar",
    sale: null,
  })!;
  assertEquals(push.body, "ANA PRUEBA NORTE · 2 ventas por cobrar");
  assertEquals(push.data.step, "review");
  assertEquals(buildBankTransferPush({ ...row, sale: null }), null);
});

Deno.test("contestada, dice en qué quedó y reemplaza a la misma sin sonar", () => {
  const done = buildBankTransferPush({
    ...row,
    show: "done",
    words: "Anotado · PG-09001 · Ana",
    sound: false,
  })!;
  assertEquals(done.body, "Anotado · PG-09001 · Ana");
  assertEquals(done.data.step, "done");
  assertEquals(done.data.sound, "");
  assertEquals(done.tag, buildBankTransferPush(row)!.tag);
});

Deno.test("cerrada sin nada que decir va vacía: el teléfono la saca", () => {
  const gone = buildBankTransferPush({
    ...row,
    show: "gone",
    words: null,
    sale: null,
    sound: false,
  })!;
  assertEquals([gone.body, gone.data.step], ["", "done"]);
});

Deno.test("los datos del aviso no llevan la clave ni a quién le llega", () => {
  const sent = JSON.stringify(buildBankTransferPush(row));
  assert(!/people|persona|key/.test(sent));
});

Deno.test("los botones van sólo a la app de Android que dice su versión", () => {
  const phone = { kind: "app" as const, device_type: "android" };
  assert(hasButtons({ ...phone, app_build: 2273 }));
  assert(!hasButtons({ ...phone, app_build: null }));
  assert(!hasButtons({ ...phone, device_type: "ios", app_build: 9 }));
  assert(!hasButtons({ kind: "browser", device_type: null, app_build: 9 }));
  assertEquals(routeForOlderApps(row), "/sales/invoices/" + row.sale!.id);
  assertEquals(routeForOlderApps({ ...row, sale: null }), "/dashboard");
});

Deno.test("cada clave es otra, y su huella es la que compara la base", async () => {
  const one = await newButtonKey();
  assertEquals(one.key.length, 64);
  assertEquals(one.hash.length, 64);
  assertNotEquals(one.key, (await newButtonKey()).key);
  assertNotEquals(one.key, one.hash);
});
