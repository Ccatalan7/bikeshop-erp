import { assertEquals } from "https://deno.land/std@0.224.0/assert/mod.ts";
import {
  couponDigest,
  couponPageText,
  couponsRequest,
  downloadCouponPage,
  readCoupons,
} from "./aliexpress_coupons.ts";

const page = `<html><head><style>a{}</style><script>var x = "CLXX99";</script></head><body>
<h1>C&oacute;digos de&nbsp;AliExpress</h1><p>Le&#237;do el <b>02/01/2027</b> a las 10:15</p>
<table><tr><td>CLCD13</td><td>$13.000</td><td>desde $98.000</td></tr><tr><td>CLCD20</td><td>$20.000</td><td>desde $160.000</td></tr></table>
<!-- CLZZ00 --><h2>Sigue con esto</h2><p>Código de otra tienda: OTRA10</p></body></html>`;

function answer(sales: unknown, stop = "end_turn") {
  return { stop_reason: stop, content: [{ type: "text", text: JSON.stringify({ sales }) }] };
}

Deno.test("la página queda en el texto que se ve, sin el pie", () => {
  const text = couponPageText(page);
  assertEquals(
    text.includes("CLXX99") || text.includes("CLZZ00") || text.includes("OTRA10"),
    false,
  );
  assertEquals(text.split("\n").slice(1, 4), ["Leído el", "02/01/2027", "a las 10:15"]);
  assertEquals(text.includes("CLCD13\n$13.000\ndesde $98.000"), true);
});

Deno.test("una lectura a otra hora de lo mismo no es una página nueva", async () => {
  const text = couponPageText(page);
  assertEquals(await couponDigest(text), await couponDigest(text.replace("10:15", "16:40")));
  assertEquals(
    await couponDigest(text) === await couponDigest(text.replace("13.000", "14.000")),
    false,
  );
});

Deno.test("la pregunta lleva el día y la página, y nada más", () => {
  const request = couponsRequest("CLCD13", "2027-01-02");
  assertEquals(
    (request.messages as { content: string }[])[0].content,
    "Hoy es 2027-01-02.\n\n<pagina>\nCLCD13\n</pagina>",
  );
});

Deno.test("se guardan los códigos que la página nombra, con su último día", () => {
  const text = couponPageText(page);
  const read = readCoupons(
    answer([{
      name: " Choice Day ",
      starts_on: null,
      ends_on: "2027-01-07",
      coupons: [
        { code: "CLCD13", over: 98000, off: 13000 },
        { code: "INVENTADO", over: 98000, off: 13000 },
        { code: "CLCD20", over: 160000, off: 20000 },
      ],
    }]),
    text,
  );
  assertEquals(read, {
    sales: [{
      name: "Choice Day",
      starts_on: null,
      ends_on: "2027-01-07",
      coupons: [{ code: "CLCD13", over: 98000, off: 13000 }, {
        code: "CLCD20",
        over: 160000,
        off: 20000,
      }],
    }],
    failure: null,
  });
});

Deno.test("sin fecha de término, o con una que no existe, no hay campaña", () => {
  const coupons = [{ code: "CLCD13", over: 98000, off: 13000 }];
  for (const ends_on of ["", "7 de enero", "2027-02-31"]) {
    assertEquals(
      readCoupons(answer([{ name: "x", starts_on: null, ends_on, coupons }]), "CLCD13").sales,
      [],
    );
  }
});

Deno.test("una respuesta cortada o que no se entiende se dice, no se guarda", () => {
  assertEquals(readCoupons(answer([], "max_tokens"), "").sales, []);
  assertEquals(readCoupons(answer([], "max_tokens"), "").failure === null, false);
  assertEquals(
    readCoupons({ stop_reason: "end_turn", content: [{ type: "text", text: "no" }] }, "").failure,
    "respuesta_invalida",
  );
  assertEquals(readCoupons(answer([]), ""), { sales: [], failure: null });
});

Deno.test("si la página no abre o no es una página, no se lee", async () => {
  const reply = (body: string, init: ResponseInit) =>
    (() => Promise.resolve(new Response(body, init))) as unknown as typeof fetch;
  assertEquals(await downloadCouponPage(reply("no", { status: 503 })), null);
  assertEquals(
    await downloadCouponPage(reply("{}", { headers: { "content-type": "application/json" } })),
    null,
  );
  assertEquals(
    await downloadCouponPage((() => Promise.reject(new Error("red"))) as unknown as typeof fetch),
    null,
  );
  const read = await downloadCouponPage(reply(page, { headers: { "content-type": "text/html" } }));
  assertEquals(read?.includes("CLCD20"), true);
});
