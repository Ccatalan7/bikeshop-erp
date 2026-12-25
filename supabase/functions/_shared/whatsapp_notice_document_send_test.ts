import { assert, assertEquals } from "https://deno.land/std@0.168.0/testing/asserts.ts";
import type { TrustedWhatsAppOutbox } from "../whatsapp-send/index.ts";

// El aviso «Presupuesto listo» con su PDF (20261107130000), de la cola a
// Meta: whatsapp-send pide el PDF a la tienda con el código del aviso, lo
// sube a Meta, lo pone en el encabezado y deja la clave del trabajo en
// «Aprobar presupuesto». Base y proveedores sintéticos: nada sale de la prueba.
Deno.env.set("SUPABASE_URL", "https://outbox-test.invalid");
Deno.env.set("WHATSAPP_ACCESS_TOKEN", "synthetic-test-token");
// Only a call from the app (no queue) reads these; the queue never does.
Deno.env.set("SUPABASE_ANON_KEY", "synthetic-anon-key");
Deno.env.set("SUPABASE_SERVICE_ROLE_KEY", "synthetic-service-key");
const { handleWhatsAppSend } = await import("../whatsapp-send/index.ts");

const tenant = "9f032200-0000-4000-8000-000000000001";
const conversation = "9f032200-0000-4000-8000-000000000141";
const actor = "9f032200-0000-4000-8000-000000000091";
const message = "9f032200-0000-4000-8000-000000000151";
const customer = "9f032200-0000-4000-8000-000000000011";
const job = "9f032200-0000-4000-8000-000000000021";
const code = "Zq81TfY0LwmR4pXc".padEnd(43, "q");
const pdf = new TextEncoder().encode("%PDF-1.4\n%sintetico\n");

interface Kept {
  uploads: { bucket: string; path: string; size: number }[];
  calls: { name: string; params: Record<string, unknown> }[];
}

function fakeDatabase(
  options: { storeUrl?: string; quotationStatus?: string } = {},
  kept: Kept = { uploads: [], calls: [] },
) {
  return {
    from(table: string) {
      const filters: Record<string, unknown> = {};
      let updating = false;
      const result = () => {
        if (updating) return { data: null, error: null };
        if (table === "website_settings") {
          assertEquals(filters.tenant_id, tenant);
          assertEquals(filters.key, "store_url");
          return { data: { value: options.storeUrl ?? "https://vinabike.cl" }, error: null };
        }
        if (table === "conversations") {
          return {
            data: { id: conversation, tenant_id: tenant, context_type: "job", context_id: job },
            error: null,
          };
        }
        if (table === "whatsapp_channels") {
          return {
            data: { id: "channel", phone_number_id: "synthetic-channel", is_active: true },
            error: null,
          };
        }
        if (table === "mechanic_jobs") {
          assertEquals(filters.tenant_id, tenant);
          return {
            data: {
              id: job,
              tenant_id: tenant,
              customer_id: customer,
              deleted_at: null,
              quotation_status: options.quotationStatus ?? "pending",
              quotation_valid_until: null,
            },
            error: null,
          };
        }
        return { data: [], error: null };
      };
      const query = {
        select(_value: string) { return query; },
        update(_value: unknown) { updating = true; return query; },
        eq(key: string, value: unknown) { filters[key] = value; return query; },
        is(_key: string, _value: unknown) { return query; },
        in(_key: string, _value: unknown) { return query; },
        lt(_key: string, _value: unknown) { return query; },
        limit(_value: number) { return query; },
        maybeSingle() { return Promise.resolve(result()); },
        then(resolve: (value: unknown) => unknown) { return Promise.resolve(result()).then(resolve); },
      };
      return query;
    },
    rpc(name: string, params: Record<string, unknown> = {}) {
      kept.calls.push({ name, params });
      return Promise.resolve({
        data: name === "ensure_whatsapp_conversation_binding"
          ? { binding_id: "binding", conversation_id: conversation, customer_id: customer }
          : null,
        error: null,
      });
    },
    storage: {
      from: (bucket: string) => ({
        download: () => Promise.resolve({ data: null, error: null }),
        upload: (path: string, bytes: Uint8Array) => {
          kept.uploads.push({ bucket, path, size: bytes.byteLength });
          return Promise.resolve({ error: null });
        },
      }),
    },
  } as unknown as TrustedWhatsAppOutbox["adminClient"];
}

async function send(options: {
  store?: (request: Request) => Response;
  storeUrl?: string;
  quotationStatus?: string;
  body?: Record<string, unknown>;
}) {
  const previousFetch = globalThis.fetch;
  // Lo que la función deja para después de contestar. Se espera de verdad: una
  // vuelta del reloj no alcanzaba en una máquina cargada (2026-12-25).
  const later: Promise<unknown>[] = [];
  const edge = globalThis as { EdgeRuntime?: unknown };
  const previousEdge = edge.EdgeRuntime;
  edge.EdgeRuntime = { waitUntil: (work: Promise<unknown>) => later.push(work) };
  const calls: { url: string; request: Request }[] = [];
  const kept: Kept = { uploads: [], calls: [] };
  const patches: Parameters<TrustedWhatsAppOutbox["persist"]>[0][] = [];
  globalThis.fetch = ((input: Request | URL | string, init?: RequestInit) => {
    const request = new Request(input, init);
    calls.push({ url: request.url, request: request.clone() });
    if (request.url.endsWith("/cuenta/aviso.pdf")) {
      return Promise.resolve(
        options.store?.(request) ??
          new Response(pdf, {
            headers: {
              "content-type": "application/pdf",
              "content-disposition": 'attachment; filename="Presupuesto PG-00671.pdf"',
            },
          }),
      );
    }
    if (request.url.endsWith("/media")) {
      return Promise.resolve(Response.json({ id: "synthetic-media-id" }));
    }
    return Promise.resolve(Response.json({ messages: [{ id: "wamid.synthetic" }] }));
  }) as typeof fetch;
  try {
    const response = await handleWhatsAppSend(
      new Request("https://outbox-test.invalid", {
        method: "POST",
        body: JSON.stringify({
          conversationId: conversation,
          phoneNumber: "+56923234545",
          contactName: "Camila Torres Soto",
          customerId: customer,
          contextType: "job",
          contextId: job,
          type: "template",
          templateName: "taller_presupuesto_pdf_v1",
          templateLanguage: "es_CL",
          caption: "Hola Camila Torres Soto, te enviamos el presupuesto de tu trabajo PG-00671 por $59.990. ¿Lo apruebas?",
          templateComponents: [{
            type: "body",
            parameters: [
              { type: "text", text: "Camila Torres Soto" },
              { type: "text", text: "PG-00671" },
              { type: "text", text: "$59.990" },
            ],
          }],
          templateDocumentToken: code,
          actionType: "approve_quote",
          actionKind: "job",
          actionTargetId: job,
          amount: 59990,
          metadata: {
            client_message_id: "workshop-notice:sintetico",
            template_purpose: "workshop_quote_ready",
          },
          ...(options.body ?? {}),
        }),
      }),
      {
        adminClient: fakeDatabase(options, kept),
        userId: actor,
        tenantId: tenant,
        messageId: message,
        beforeProviderSend: async () => true,
        persist: async (patch) => { patches.push(patch); },
      },
    );
    // Lo que sigue después de contestar (guardar el PDF que salió).
    await Promise.all(later);
    return { response, calls, patches, kept };
  } finally {
    globalThis.fetch = previousFetch;
    edge.EdgeRuntime = previousEdge;
  }
}

Deno.test("the quote travels as a PDF with its approval key in the reply button", async () => {
  const { response, calls, patches } = await send({});
  assertEquals(response.status, 200, await response.clone().text());

  const store = calls.find((call) => call.url.endsWith("/cuenta/aviso.pdf"))!;
  assertEquals(store.url, "https://vinabike.cl/cuenta/aviso.pdf");
  assertEquals(await store.request.json(), { token: code });
  assert(calls.some((call) => call.url.endsWith("/synthetic-channel/media")), "the PDF goes to Meta");

  const graph = calls.find((call) => call.url.endsWith("/synthetic-channel/messages"))!;
  const payload = await graph.request.json();
  assertEquals(payload.type, "template");
  assertEquals(payload.template.name, "taller_presupuesto_pdf_v1");
  const components = payload.template.components as Record<string, unknown>[];
  assertEquals(components[0], {
    type: "header",
    parameters: [{
      type: "document",
      document: { id: "synthetic-media-id", filename: "Presupuesto PG-00671.pdf" },
    }],
  });
  assertEquals((components[1].parameters as { text: string }[])[0].text, "Camila", "first name");
  const replies = components.filter((component) => component.sub_type === "quick_reply");
  assertEquals(replies.length, 2);
  const approve = (replies[0].parameters as { payload: string }[])[0].payload;
  assert(
    new RegExp(`^job:${job}:approve_quote:\\d{13}$`).test(approve),
    `the approve reply carries the job key, got ${approve}`,
  );
  assertEquals(replies[1], {
    type: "button",
    sub_type: "quick_reply",
    index: "1",
    parameters: [{ type: "payload", payload: "respuesta:1" }],
  });

  // The chat keeps the quote card with the same key, waiting for the answer.
  const persisted = patches.at(-1)!;
  assertEquals(persisted.type, "action_request");
  const metadata = persisted.metadata as Record<string, unknown>;
  assertEquals(metadata.action_token, approve);
  assertEquals(metadata.target_id, job);
  assertEquals(metadata.status, "pending");
  assertEquals(metadata.amount, 59990);
  assertEquals(metadata.workshop_notice_document_filename, "Presupuesto PG-00671.pdf");
});

// The comprobante reaches the customer as a document with its text below:
// the ERP shows it the same way (2026-11-10: «¿no debería ir adjunto el
// comprobante de entrega?» — it went, but the bubble was plain text).
Deno.test("a delivery notice is kept as the document the customer received", async () => {
  const { response, patches } = await send({
    body: {
      templateName: "taller_entregada_pdf_v2",
      caption: "Hola Camila, gracias por dejar tu Trek Marlin 6 en nuestras manos.",
      templateComponents: [{
        type: "body",
        parameters: [
          { type: "text", text: "Camila Torres Soto" },
          { type: "text", text: "Trek Marlin 6" },
          { type: "text", text: "24 de noviembre" },
        ],
      }],
      actionType: undefined,
      actionKind: undefined,
      actionTargetId: undefined,
      amount: undefined,
      metadata: {
        client_message_id: "workshop-notice:sintetico-entrega",
        template_purpose: "workshop_delivered",
      },
    },
  });
  assertEquals(response.status, 200, await response.clone().text());
  const persisted = patches.at(-1)!;
  assertEquals(persisted.type, "file");
  const metadata = persisted.metadata as Record<string, unknown>;
  assertEquals(metadata.whatsapp_media_id, "synthetic-media-id");
  assertEquals(metadata.content_type, "application/pdf");
  assertEquals(metadata.filename, metadata.workshop_notice_document_filename);
});

Deno.test("without its PDF the notice is not sent", async () => {
  const refused = await send({ store: () => new Response("no", { status: 404 }) });
  assertEquals(refused.response.status, 502);
  assert(!refused.calls.some((call) => call.url.endsWith("/messages")), "nothing reaches Meta");

  const badStore = await send({ storeUrl: "http://127.0.0.1:8080" });
  assertEquals(badStore.response.status, 409);
  assert(!badStore.calls.some((call) => call.url.includes("127.0.0.1")), "an unsafe address is never asked");
});

Deno.test("a caller can neither attach a file nor skip the code", async () => {
  const withFile = await send({ body: { attachmentId: "9f032200-0000-4000-8000-000000000161" } });
  assertEquals(withFile.response.status, 400);
  const withoutCode = await send({ body: { templateDocumentToken: undefined } });
  assertEquals(withoutCode.response.status, 400);
  const codeOnAnother = await send({
    body: { templateName: "taller_presupuesto_v2", actionType: undefined },
  });
  assertEquals(codeOnAnother.response.status, 400);
});

// The open order a supplier gets by itself in the morning (20261122030000):
// the database queues the document template with the order's one-time code,
// and the store draws the same PDF the purchasing assistant attaches.
const supplierOrderBody = {
  contactName: "Álvaro Curín",
  customerId: undefined,
  contextType: "purchase_order",
  contextId: "9f032200-0000-4000-8000-000000000171",
  templateName: "documento_adjunto_v1",
  caption: "Hola Álvaro, te enviamos el documento adjunto desde Viñabike. Si tienes dudas, responde este mensaje.",
  templateComponents: [{
    type: "body",
    parameters: [{ type: "text", text: "Álvaro" }],
  }],
  actionType: undefined,
  actionKind: undefined,
  actionTargetId: undefined,
  amount: undefined,
  metadata: {
    client_message_id: "supplier-order:sintetico",
    template_purpose: "document_attached",
    greeting_name_source: "contact_preference",
  },
};

Deno.test("a supplier's morning order travels in the document template with the store's PDF", async () => {
  const { response, calls, patches } = await send({
    body: supplierOrderBody,
    store: () =>
      new Response(pdf, {
        headers: {
          "content-type": "application/pdf",
          "content-disposition": 'attachment; filename="pedido_PED-202611-48213.pdf"',
        },
      }),
  });
  assertEquals(response.status, 200, await response.clone().text());
  const store = calls.find((call) => call.url.endsWith("/cuenta/aviso.pdf"))!;
  assertEquals(await store.request.json(), { token: code });

  const graph = calls.find((call) => call.url.endsWith("/synthetic-channel/messages"))!;
  const payload = await graph.request.json();
  assertEquals(payload.template.name, "documento_adjunto_v1");
  const components = payload.template.components as Record<string, unknown>[];
  assertEquals(components[0], {
    type: "header",
    parameters: [{
      type: "document",
      document: { id: "synthetic-media-id", filename: "pedido_PED-202611-48213.pdf" },
    }],
  });
  assertEquals((components[1].parameters as { text: string }[])[0].text, "Álvaro");

  // The supplier's chat keeps the PDF that left, not a text.
  const persisted = patches.at(-1)!;
  assertEquals(persisted.type, "file");
  const metadata = persisted.metadata as Record<string, unknown>;
  assertEquals(metadata.filename, "pedido_PED-202611-48213.pdf");
  assertEquals(metadata.content_type, "application/pdf");
});

Deno.test("the document template takes a code only from the queue, never with a file", async () => {
  const withFile = await send({
    body: { ...supplierOrderBody, attachmentId: "9f032200-0000-4000-8000-000000000161" },
  });
  assertEquals(withFile.response.status, 400);
  assert(!withFile.calls.some((call) => call.url.endsWith("/cuenta/aviso.pdf")), "the store is not asked");

  // From the app (no queue), the document template still asks for its file.
  const direct = await handleWhatsAppSend(
    new Request("https://outbox-test.invalid", {
      method: "POST",
      headers: { Authorization: "Bearer synthetic" },
      body: JSON.stringify({
        conversationId: conversation,
        phoneNumber: "+56923234545",
        type: "template",
        templateLanguage: "es_CL",
        templateDocumentToken: code,
        ...supplierOrderBody,
      }),
    }),
  );
  assertEquals(direct.status, 400);
});

// La recepción que el cliente acepta (20261224020000).
const receptionVersion = "9f032200-0000-4000-8000-000000000181";
const receptionStore = (accepted: boolean) => () =>
  new Response(pdf, {
    headers: {
      "content-type": "application/pdf",
      "content-disposition": accepted
        ? "attachment; filename=\"Recepcion PG-00671, aceptada.pdf\"; filename*=UTF-8''Recepci%C3%B3n%20PG-00671%2C%20aceptada.pdf"
        : "attachment; filename=\"Recepcion PG-00671.pdf\"; filename*=UTF-8''Recepci%C3%B3n%20PG-00671.pdf",
      "x-recepcion": `${receptionVersion}${accepted ? "; aceptada" : ""}`,
    },
  });

// «Firmar con el dedo» (20261224080000): el enlace llega al celular y a ninguna otra parte.
Deno.test("the reception to sign keeps its link, and the chat does not", async () => {
  const code = "Qx7mP2kR9vT4wL8nB3cF6hJ1sD5gY0aZ_abcdefghij";
  const { response, calls, patches } = await send({
    store: receptionStore(false),
    body: {
      templateName: "taller_recepcion_pdf_v2",
      caption: "Hola Camila, ya tenemos tu Trek 3700 en el taller.",
      templateComponents: [
        {
          type: "body",
          parameters: [{ type: "text", text: "Camila" }, { type: "text", text: "Trek 3700" }],
        },
        { type: "button", sub_type: "url", index: "1", parameters: [{ type: "text", text: code }] },
      ],
      actionType: "accept_reception",
      amount: undefined,
      metadata: {
        client_message_id: "workshop-notice:sintetico-firma",
        template_purpose: "workshop_received",
        workshop_notice_id: "9f032200-0000-4000-8000-000000000191",
      },
    },
  });
  assertEquals(response.status, 200, await response.clone().text());
  const graph = calls.find((call) => call.url.endsWith("/synthetic-channel/messages"))!;
  const components = (await graph.request.json()).template.components as Record<string, unknown>[];
  assertEquals(
    components.filter((component) => component.type === "button")
      .map((component) => [component.sub_type, component.index]).sort(),
    [["quick_reply", "0"], ["url", "1"]],
  );
  const link = components.find((component) => component.sub_type === "url")!;
  assertEquals(link.parameters, [{ type: "text", text: code }]);
  assert(!JSON.stringify(patches).includes(code), "the chat keeps no code");
});

Deno.test("the reception goes out with its acceptance key and its exact PDF is kept", async () => {
  const { response, calls, patches, kept } = await send({
    store: receptionStore(false),
    body: {
      templateName: "taller_recepcion_pdf_v1",
      caption: "Hola Camila, ya tenemos tu Trek 3700 en el taller.",
      templateComponents: [{
        type: "body",
        parameters: [{ type: "text", text: "Camila" }, { type: "text", text: "Trek 3700" }],
      }],
      actionType: "accept_reception",
      amount: undefined,
      metadata: {
        client_message_id: "workshop-notice:sintetico-recepcion",
        template_purpose: "workshop_received",
        workshop_notice_id: "9f032200-0000-4000-8000-000000000191",
      },
    },
  });
  assertEquals(response.status, 200, await response.clone().text());
  const graph = calls.find((call) => call.url.endsWith("/synthetic-channel/messages"))!;
  const components = (await graph.request.json()).template.components as Record<string, unknown>[];
  assertEquals(
    (components[0].parameters as { document: { filename: string } }[])[0].document.filename,
    "Recepción PG-00671.pdf",
  );
  const accept = (components.find((component) =>
    component.sub_type === "quick_reply" && component.index === "0"
  )!.parameters as { payload: string }[])[0].payload;
  assert(new RegExp(`^job:${job}:accept_reception:\\d{13}$`).test(accept), accept);

  const metadata = patches.at(-1)!.metadata as Record<string, unknown>;
  assertEquals(patches.at(-1)!.type, "action_request");
  assertEquals(metadata.action_token, accept);
  assertEquals(metadata.action_reject_token, null);
  assertEquals(metadata.action_allowed_actions, ["accept_reception"]);
  assertEquals(metadata.workshop_notice_id, "9f032200-0000-4000-8000-000000000191");

  assertEquals(kept.uploads.length, 1);
  assertEquals(kept.uploads[0].bucket, "customer-papers");
  assert(
    new RegExp(`^${tenant}/recepcion/${receptionVersion}/[0-9a-f]{16}\\.pdf$`).test(kept.uploads[0].path),
    kept.uploads[0].path,
  );
  const registered = kept.calls.find((call) => call.name === "job_reception_file_kept_v1")!;
  assertEquals(registered.params.p_tenant_id, tenant);
  assertEquals(registered.params.p_document_id, receptionVersion);
  assertEquals(registered.params.p_accepted, false);
  assertEquals(registered.params.p_storage_path, kept.uploads[0].path);
  assertEquals(registered.params.p_size_bytes, pdf.byteLength);
});

Deno.test("the accepted copy answers as a document, only from the queue", async () => {
  const copy = {
    type: "document",
    templateName: undefined,
    templateLanguage: undefined,
    templateComponents: undefined,
    caption: "Gracias, Camila. Te dejamos tu copia con la aceptación.",
    documentFilename: "Recepción PG-00671, aceptada.pdf",
    actionType: undefined,
    actionKind: undefined,
    actionTargetId: undefined,
    amount: undefined,
    metadata: { client_message_id: "card-reply:sintetico", source: "workshop_card_reply" },
  };
  const { response, calls, patches, kept } = await send({ store: receptionStore(true), body: copy });
  assertEquals(response.status, 200, await response.clone().text());
  const graph = calls.find((call) => call.url.endsWith("/synthetic-channel/messages"))!;
  assertEquals((await graph.request.json()).document, {
    id: "synthetic-media-id",
    filename: "Recepción PG-00671, aceptada.pdf",
    caption: "Gracias, Camila. Te dejamos tu copia con la aceptación.",
  });
  assertEquals(patches.at(-1)!.type, "file");
  assertEquals((patches.at(-1)!.metadata as Record<string, unknown>).content_type, "application/pdf");
  assert(kept.uploads[0].path.endsWith("-aceptada.pdf"), kept.uploads[0].path);

  // Desde la app, un documento sigue pidiendo su archivo.
  const direct = await handleWhatsAppSend(
    new Request("https://outbox-test.invalid", {
      method: "POST",
      headers: { Authorization: "Bearer synthetic" },
      body: JSON.stringify({
        ...copy,
        conversationId: conversation,
        phoneNumber: "+56923234545",
        templateDocumentToken: code,
      }),
    }),
  );
  assertEquals(direct.status, 400);
});
