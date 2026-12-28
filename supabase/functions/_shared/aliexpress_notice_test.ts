import { assertEquals } from "https://deno.land/std@0.168.0/testing/asserts.ts";
import { isFromAliExpress, readNotice, signNotice } from "./aliexpress_notice.ts";

const app = { key: "123456", secret: "clave-de-prueba" };
const body = JSON.stringify({
  data: { buyerId: 7000005678, orderId: 8300000000015678, orderStatus: "PaymentAuthorized" },
  message_type: 53,
  seller_id: "1234",
  site: "ae_global",
  timestamp: 1719389200,
});

Deno.test("la firma es la de la aplicación sobre el cuerpo tal como llegó", async () => {
  const signature = await signNotice(body, app);
  // Con openssl: printf '%s' "123456$body" | openssl dgst -sha256 -hmac clave-de-prueba
  assertEquals(signature.length, 64);
  assertEquals(await isFromAliExpress(body, signature, app), true);
  assertEquals(await isFromAliExpress(body, ` ${signature.toUpperCase()} `, app), true);
  assertEquals(await isFromAliExpress(body + " ", signature, app), false);
  assertEquals(await isFromAliExpress(body, signature, { ...app, secret: "otra" }), false);
  assertEquals(await isFromAliExpress(body, signature.slice(0, 63), app), false);
  assertEquals(await isFromAliExpress(body, "", app), false);
  assertEquals(await isFromAliExpress(body, null, app), false);
});

Deno.test("del aviso salen la cuenta, el número y qué pasó", () => {
  assertEquals(readNotice(body), {
    buyer: "7000005678",
    orderId: "8300000000015678",
    status: "PaymentAuthorized",
  });
  // Más largo que lo que cabe en un número de JavaScript.
  assertEquals(
    readNotice('{"data":{"buyerId":7000005678,"orderId":83000000000000015678}}')?.orderId,
    "83000000000000015678",
  );
});

Deno.test("lo que no habla de un pedido no se anota", () => {
  for (
    const other of [
      "",
      "no es json",
      "null",
      "[]",
      '{"message_type":0,"data":{"test":"push"}}',
      '{"data":{"buyerId":"7000005678","orderId":"abc"}}',
    ]
  ) assertEquals(readNotice(other), null);
});
