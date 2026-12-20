import { assert, assertEquals, assertRejects } from "https://deno.land/std@0.224.0/assert/mod.ts";
import { downloadMailAttachment, HttpError } from "./mail_attachment.ts";

const tenantId = crypto.randomUUID();
const messageId = crypto.randomUUID();
const providerId = "reference/one";
const file = {
  filename: "cartola.pdf",
  mime_type: "application/pdf",
  attachment_id: "one",
  part_id: "2",
  size: 3,
};

type Admin = Parameters<typeof downloadMailAttachment>[0];

function fixture(provider = "gmail", active = true, size = 3, expired = false) {
  const mailbox_id = crypto.randomUUID();
  const address = "tesoreria@example.invalid";
  const account = {
    id: crypto.randomUUID(),
    tenant_id: tenantId,
    is_active: true,
    provider,
    account_email: address,
    provider_account_id: "account",
    access_token: crypto.randomUUID(),
    refresh_token: crypto.randomUUID(),
    token_expires_at: new Date(Date.now() + (expired ? -1 : 1) * 3600000).toISOString(),
  };
  const rows: Record<string, Record<string, unknown>[]> = {
    mail_messages: [{
      id: messageId,
      tenant_id: tenantId,
      mailbox_id,
      provider_message_id: providerId,
      provider_folder_id: "folder",
      attachments: [{ ...file, size }],
    }],
    mail_mailboxes: [{ id: mailbox_id, tenant_id: tenantId, provider, address, is_active: active }],
    email_accounts: [account],
  };
  const admin = {
    from(table: string) {
      let values = rows[table];
      return {
        select() {
          return this;
        },
        eq(key: string, value: unknown) {
          values = values.filter((v) => v[key] === value);
          return this;
        },
        maybeSingle() {
          return Promise.resolve({ data: values[0] ?? null, error: null });
        },
        get data() {
          return values;
        },
      };
    },
  } as unknown as Admin;
  return admin;
}

async function withProvider(handler: (url: string) => Response, task: () => Promise<void>) {
  const oldFetch = globalThis.fetch;
  const oldEnv = Deno.env.get;
  try {
    Deno.env.get = (name) =>
      name.endsWith("_ORIGIN") ? "https://provider.invalid" : crypto.randomUUID();
    globalThis.fetch = (input) => Promise.resolve(handler(String(input)));
    await task();
  } finally {
    globalThis.fetch = oldFetch;
    Deno.env.get = oldEnv;
  }
}

Deno.test("la misma descarga sirve a correo y cartolas con los ids de Gmail renovados", async () => {
  const paths: string[] = [];
  await withProvider((url) => {
    paths.push(url);
    if (url.endsWith("/one")) return new Response(null, { status: 404 });
    if (url.endsWith("?format=full")) {
      return Response.json({
        payload: {
          parts: [{
            filename: file.filename,
            partId: file.part_id,
            mimeType: file.mime_type,
            body: { attachmentId: "new" },
          }],
        },
      });
    }
    assert(url.endsWith("/new"));
    return Response.json({ data: "-___" });
  }, async () => {
    const result = await downloadMailAttachment(fixture(), tenantId, messageId, file.attachment_id);
    assertEquals(result, {
      filename: file.filename,
      mime_type: file.mime_type,
      size: 3,
      data_base64: "+///",
    });
    assertEquals(paths.length, 3);
    assert(paths.every((url) => url.includes("reference%2Fone")));
  });
});

Deno.test("Zoho entrega el binario y conserva los errores del proveedor", async () => {
  let status = 200;
  await withProvider((url) => {
    assert(
      url.endsWith("/accounts/account/folders/folder/messages/reference%2Fone/attachments/one"),
    );
    return new Response(new Uint8Array([1, 2, 3]), { status });
  }, async () => {
    const download = () => downloadMailAttachment(fixture("zoho"), tenantId, messageId, "one");
    assertEquals((await download()).data_base64, "AQID");
    status = 404;
    assertEquals((await assertRejects(download, HttpError)).status, 404);
    status = 403;
    assertEquals((await assertRejects(download, HttpError)).status, 502);
  });
});

Deno.test("rechaza otro taller, casilla apagada, adjunto ajeno o demasiado grande antes de descargar", async () => {
  const read = (admin: Admin, tenant = tenantId, id = "one") =>
    downloadMailAttachment(admin, tenant, messageId, id);
  assertEquals(
    (await assertRejects(() => read(fixture(), crypto.randomUUID()), HttpError)).status,
    404,
  );
  assertEquals((await assertRejects(() => read(fixture("gmail", false)), HttpError)).status, 404);
  assertEquals(
    (await assertRejects(() => read(fixture(), tenantId, "missing"), HttpError)).status,
    404,
  );
  assertEquals(
    (await assertRejects(() => read(fixture("gmail", true, 16 * 1024 * 1024)), HttpError)).status,
    413,
  );
});

Deno.test("lectura del banco con renovación en memoria, sin actualizar la conexión", async () => {
  let calls = 0;
  await withProvider((url) => {
    calls++;
    return url.endsWith("/token")
      ? Response.json({ access_token: crypto.randomUUID() })
      : Response.json({ data: "AQID" });
  }, async () => {
    // La base simulada sólo permite leer.
    const result = await downloadMailAttachment(
      fixture("gmail", true, 3, true),
      tenantId,
      messageId,
      file.part_id,
      { persistRefresh: false },
    );
    assertEquals(result.data_base64, "AQID");
    assertEquals(calls, 2);
  });
});
