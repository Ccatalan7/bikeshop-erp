import { fields, handle } from "./index.ts";
function assert(ok: unknown): asserts ok {
  if (!ok) throw Error("assertion failed");
}
const req = (extra = {}) =>
  new Request("http://localhost/", {
    method: "POST",
    headers: { authorization: "Bearer session" },
    body: JSON.stringify({
      photo: "/9j/AA==",
      facts: { brand: "Marca", name: "private", notes: "private" },
      ...extra,
    }),
  });
const base = {
  key: "test",
  authorize: async () => true,
  run: async (_: unknown) => {
    throw Error("unexpected request");
  },
};
Deno.test("una sola imagen, campos permitidos y formato estricto", async () => {
  let calls = 0;
  const result = await handle(req(), {
    ...base,
    run: async (body) => {
      calls++;
      const p = JSON.stringify(body);
      assert(
        !p.includes("private") && p.includes("Marca") && p.includes("input_image") &&
          p.includes("json_schema") && p.includes('"strict":true') && p.includes('"store":false'),
      );
      const response = {
        clear: true,
        ...Object.fromEntries(
          fields.map((k) => [k, { value: null, confidence: "unknown", evidence: null }]),
        ),
      };
      return Response.json({
        status: "completed",
        output: [{
          type: "message",
          content: [{ type: "output_text", text: JSON.stringify(response) }],
        }],
      });
    },
  });
  assert(calls === 1 && result.status === 200 && Object.keys(await result.json()).length === 10);
});
Deno.test("no hay llamada sin acceso, sin llave o con una URL externa", async () => {
  assert((await handle(req(), { ...base, authorize: async () => false })).status === 403);
  assert((await handle(req(), { ...base, key: "" })).status === 503);
  assert((await handle(req({ photo: "https://example.com" }), base)).status === 400);
});
Deno.test("imagen borrosa descarta todo y falla del proveedor no se reintenta", async () => {
  let n = 0;
  const result = await handle(req(), {
    ...base,
    run: async () =>
      Response.json({
        status: "completed",
        output: [{
          type: "message",
          content: [{ type: "output_text", text: '{"clear":false,"brand":{"value":"fake"}}' }],
        }],
      }),
  });
  assert(JSON.stringify(await result.json()) === '{"clear":false}');
  const failed = await handle(req(), {
    ...base,
    run: async () => {
      n++;
      return new Response("private", { status: 429 });
    },
  });
  assert(n === 1 && failed.status === 502 && !(await failed.text()).includes("private"));
});
