import {
  assert,
  assertEquals,
  assertRejects,
} from "https://deno.land/std@0.168.0/testing/asserts.ts";
import {
  aliExpressApp,
  AliExpressError,
  aliExpressList,
  callAliExpress,
  callAliExpressSystem,
  signAliExpress,
} from "./aliexpress_client.ts";
import {
  aliExpressAuthorizationUrl,
  aliExpressKeyWorks,
  completeAliExpressConnection,
  readAliExpressTokens,
  renewAliExpressConnection,
} from "./aliexpress_connection.ts";

const app = { key: "12345678", secret: "helloworld" };
const tenant = "9f228070-0000-4000-8000-000000000001";
const at = 1_798_000_000_000;

type Call = { name: string; args: Record<string, unknown> };
function db(answers: Record<string, unknown>) {
  const calls: Call[] = [];
  return {
    calls,
    rpc(name: string, args: Record<string, unknown> = {}) {
      calls.push({ name, args });
      return Promise.resolve({ data: answers[name] ?? null, error: null });
    },
  };
}
type Sent = { url: string; form: URLSearchParams };
function answering(body: unknown, status = 200) {
  const sent: Sent[] = [];
  const request = ((url: string | URL | Request, init?: RequestInit) => {
    sent.push({ url: String(url), form: new URLSearchParams(String(init?.body ?? "")) });
    return Promise.resolve(new Response(JSON.stringify(body), { status }));
  }) as typeof fetch;
  return { sent, request };
}
const granted = {
  access_token: "uso",
  refresh_token: "renueva",
  expires_in: 2_592_000,
  refresh_expires_in: 5_184_000,
  account: "compras@example.test",
  user_id: "10101",
  account_platform: "buyerApp",
  code: "0",
  request_id: "r1",
};

Deno.test("la firma es la de sus dos ejemplos resueltos", async () => {
  assertEquals(
    await signAliExpress(
      {
        app_key: "12345678",
        code: "3_500102_JxZ05Ux3cnnSSUm6dCxYg6Q26",
        sign_method: "sha256",
        timestamp: "1517820392000",
      },
      "helloworld",
      "/auth/token/create",
    ),
    "35607762342831B6A417A0DED84B79C05FEFBF116969C48AD6DC00279A9F4D81",
  );
  assertEquals(
    await signAliExpress({
      timestamp: "1517820392000",
      method: "aliexpress.logistics.redefining.getonlinelogisticsinfo",
      access_token: "test",
      aliexpress_category_id: "200135143",
      app_key: "123456",
      sign_method: "sha256",
      sign: "no cuenta",
    }, "helloworld"),
    "F7F7926B67316C9D1E8E15F7E66940ED3059B1638C497D77973F30046EFB5BBB",
  );
});

Deno.test("la autorización lleva el permiso y la dirección registrada", () => {
  Deno.env.set("SUPABASE_URL", "https://taller.test");
  const url = new URL(aliExpressAuthorizationUrl("ae_x", app));
  assertEquals(url.origin + url.pathname, "https://api-sg.aliexpress.com/oauth/authorize");
  assertEquals(url.searchParams.get("state"), "ae_x");
  assertEquals(url.searchParams.get("client_id"), "12345678");
  assertEquals(
    url.searchParams.get("redirect_uri"),
    "https://taller.test/functions/v1/aliexpress-oauth",
  );
});

Deno.test("la clave se prueba antes de mandar a alguien a entrar en su cuenta", async () => {
  // Lo que contestó de verdad a una clave inventada, el 2026-12-28.
  const wrong = answering({
    code: "IncompleteSignature",
    type: "ISV",
    message: "The request signature does not conform to platform standards",
    request_id: "r2",
  });
  assertEquals(await aliExpressKeyWorks(app, wrong.request, () => at), false);
  assert(wrong.sent[0].url.endsWith("/rest/auth/token/create"));
  // Con la clave buena rechaza el código, que es inventado.
  const right = answering({ code: "InvalidCode", type: "ISV", message: "Invalid code" });
  assertEquals(await aliExpressKeyWorks(app, right.request, () => at), true);
  // Sin red no se sabe: no detiene a nadie.
  const down = (() => Promise.reject(new Error("sin red"))) as typeof fetch;
  assertEquals(await aliExpressKeyWorks(app, down, () => at), true);
});

Deno.test("la clave pegada con un espacio o un salto de línea es la misma", () => {
  Deno.env.set("ALIEXPRESS_APP_KEY", " 12345678\n");
  Deno.env.set("ALIEXPRESS_APP_SECRET", "helloworld \n");
  assertEquals(aliExpressApp(), app);
  Deno.env.set("ALIEXPRESS_APP_SECRET", "  ");
  assertEquals(aliExpressApp(), null);
  Deno.env.delete("ALIEXPRESS_APP_KEY");
  Deno.env.delete("ALIEXPRESS_APP_SECRET");
});

Deno.test("la vuelta guarda las dos llaves en el taller del permiso", async () => {
  const base = db({
    redeem_aliexpress_state: { tenant_id: tenant, actor: "a1" },
    store_aliexpress_connection: true,
  });
  const { sent, request } = answering(granted);
  const answer = await completeAliExpressConnection(
    new URL("https://taller.test/?code=c1&state=ae_x"),
    base,
    app,
    request,
    () => at,
  );
  assertEquals(answer.status, 200);
  assertEquals(sent[0].url, "https://api-sg.aliexpress.com/rest/auth/token/create");
  assertEquals(sent[0].form.get("code"), "c1");
  assertEquals(sent[0].form.get("app_key"), "12345678");
  assert(/^[0-9A-F]{64}$/.test(sent[0].form.get("sign") ?? ""));
  assert(!sent[0].form.toString().includes("helloworld"), "la clave no viaja");
  assertEquals(base.calls[1], {
    name: "store_aliexpress_connection",
    args: {
      p_tenant_id: tenant,
      p_access_token: "uso",
      p_access_until: new Date(at + 2_592_000_000).toISOString(),
      p_refresh_token: "renueva",
      p_refresh_until: new Date(at + 5_184_000_000).toISOString(),
      p_account: "compras@example.test",
      p_buyer_id: "10101",
      p_actor: "a1",
      p_renewal_id: null,
    },
  });
});

Deno.test("sin permiso vigente o sin aceptar no se pide ninguna llave", async () => {
  const { sent, request } = answering(granted);
  const expired = db({});
  assertEquals(
    (await completeAliExpressConnection(
      new URL("https://taller.test/?code=c1"),
      expired,
      app,
      request,
    )).status,
    400,
  );
  const refused = db({ redeem_aliexpress_state: { tenant_id: tenant } });
  assertEquals(
    (await completeAliExpressConnection(
      new URL("https://taller.test/?state=ae_x&error=access_denied"),
      refused,
      app,
      request,
    )).status,
    400,
  );
  assertEquals(sent.length, 0);
});

Deno.test("una llave que no se renueva no es una conexión", () => {
  for (
    const body of [
      { ...granted, refresh_token: "" },
      { ...granted, refresh_expires_in: 0 },
      { ...granted, access_token: null },
      { ...granted, expires_in: "mucho" },
    ]
  ) {
    let code = "";
    try {
      readAliExpressTokens(body, at);
    } catch (error) {
      code = (error as AliExpressError).code;
    }
    assertEquals(code, "tokens_incomplete");
  }
});

Deno.test("renueva con el boleto y dice cuando otra autorización llegó antes", async () => {
  const base = db({
    redeem_aliexpress_renewal: { renewal_id: "n1", refresh_token: "renueva" },
    store_aliexpress_connection: false,
  });
  const { sent, request } = answering(granted);
  const answer = await renewAliExpressConnection(tenant, "boleto", base, app, request, () => at);
  assertEquals(answer, { status: 200, body: { ok: true, stored: false } });
  assertEquals(sent[0].url, "https://api-sg.aliexpress.com/rest/auth/token/refresh");
  assertEquals(sent[0].form.get("refresh_token"), "renueva");
  assertEquals(base.calls[1].args.p_renewal_id, "n1");
  assertEquals(base.calls[1].args.p_actor, null);
});

Deno.test("si no renueva queda anotado por qué, sin la llave", async () => {
  const base = db({ redeem_aliexpress_renewal: { renewal_id: "n1", refresh_token: "renueva" } });
  const { request } = answering({
    type: "ISV",
    code: "IllegalRefreshToken",
    message: "The specified refresh token is invalid or expired",
    request_id: "r2",
  });
  const answer = await renewAliExpressConnection(tenant, "boleto", base, app, request);
  assertEquals(answer, { status: 502, body: { ok: false, error: "IllegalRefreshToken" } });
  assertEquals(base.calls[1], {
    name: "note_aliexpress_failure",
    args: { p_tenant_id: tenant, p_renewal_id: "n1", p_error: "IllegalRefreshToken" },
  });
  const spent = db({});
  assertEquals((await renewAliExpressConnection(tenant, "x", spent, app, request)).status, 401);
  assertEquals(spent.calls.length, 1);
});

Deno.test("una consulta de negocio va firmada a /sync y abre su sobre", async () => {
  const { sent, request } = answering({
    aliexpress_ds_freight_query_response: { result: { success: true }, request_id: "r3" },
  });
  const answer = await callAliExpress(
    "aliexpress.ds.freight.query",
    { queryDeliveryReq: "{}" },
    app,
    "uso",
    request,
    { now: at },
  );
  assertEquals(answer.result, { success: true });
  assertEquals(sent[0].url, "https://api-sg.aliexpress.com/sync");
  assertEquals(sent[0].form.get("method"), "aliexpress.ds.freight.query");
  assertEquals(sent[0].form.get("timestamp"), String(at));
  const { sign, ...signed } = Object.fromEntries(sent[0].form);
  assertEquals(sign, await signAliExpress(signed, app.secret));
});

Deno.test("cada rechazo dice qué hacer", async () => {
  const refusals: [unknown, string, boolean, boolean][] = [
    [
      {
        error_response: {
          code: "15",
          sub_code: "isv.insufficient-permission",
          sub_msg: "Insufficient permission.",
          request_id: "r",
        },
      },
      "isv.insufficient-permission",
      false,
      false,
    ],
    [
      { type: "ISV", code: "IllegalAccessToken", message: "x", request_id: "r" },
      "IllegalAccessToken",
      true,
      false,
    ],
    [
      { type: "SYSTEM", code: "ApiCallLimit", message: "x", request_id: "r" },
      "ApiCallLimit",
      false,
      true,
    ],
    [{ algo: 1 }, "unexpected_answer", false, false],
  ];
  for (const [body, code, reconnect, temporary] of refusals) {
    const error = await assertRejects(
      () => callAliExpress("aliexpress.ds.product.get", {}, app, "uso", answering(body).request),
      AliExpressError,
    ) as AliExpressError;
    assertEquals([error.code, error.reconnect, error.temporary], [code, reconnect, temporary]);
  }
  const cut = await assertRejects(
    () =>
      callAliExpressSystem(
        "/auth/token/create",
        {},
        app,
        (() => {
          throw new DOMException("tarde", "TimeoutError");
        }) as unknown as typeof fetch,
      ),
    AliExpressError,
  ) as AliExpressError;
  assertEquals([cut.code, cut.temporary], ["timeout", true]);
});

Deno.test("sus listas se leen envueltas, peladas o de a una", () => {
  const row = { code: "CAINIAO_STANDARD" };
  assertEquals(aliExpressList({ delivery_option_d_t_o: [row] }), [row]);
  assertEquals(aliExpressList([row, null, "x"]), [row]);
  assertEquals(aliExpressList({ delivery_option_d_t_o: row }), [row]);
  assertEquals(aliExpressList(null), []);
  assertEquals(aliExpressList("x"), []);
});
