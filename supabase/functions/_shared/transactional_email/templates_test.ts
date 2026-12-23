import { renderTransactionalEmail, TemplateRenderError } from "./templates.ts";
import { transactionalTemplateKeys } from "./types.ts";

function assert(condition: unknown, message: string): asserts condition {
  if (!condition) throw new Error(message);
}

function basePayload() {
  return {
    schemaVersion: 1,
    store: {
      name: "Viña Bike",
      storeUrl: "https://vinabike.cl",
      logoUrl: "https://vinabike.cl/logo.png",
      currency: "CLP",
      timezone: "America/Santiago",
    },
    customer: { name: "Cliente Prueba" },
    order: {
      id: "9e000000-0000-4000-8000-000000000001",
      number: "WEB-TEST-001",
      status: "processing",
      paymentStatus: "paid",
      total: 24990,
      trackingCarrier: "Starken",
      trackingNumber: "TRACK-001",
      trackingUrl: "https://www.starken.cl/seguimiento/TRACK-001",
      refundedAmount: 24990,
    },
    items: [{ name: "Producto de prueba", quantity: 1, subtotal: 24990 }],
    document: {
      kind: "order_receipt",
      taxStatus: "not_a_tax_document",
      label: "Comprobante de pedido · No constituye documento tributario",
    },
  };
}

function transferPayload() {
  const payload = basePayload();
  return {
    ...payload,
    order: {
      ...payload.order,
      status: "confirmed",
      paymentStatus: "pending",
      paymentMethod: "transfer",
      deliveryType: "shipping",
      shippingCost: 3990,
    },
    transfer: {
      subject: "Un asunto del editor",
      body: "Su mensaje del editor <saludo>",
      bankName: "Banco del editor",
      accountType: "Cuenta corriente",
      accountNumber: "000123",
      accountHolder: "Tienda & Taller",
      rut: "1234567-8",
      contactEmail: "comprobante@example.invalid",
      instructions: "Indicación <adicional>",
    },
  };
}

Deno.test("all transactional templates render professional HTML and plain text", () => {
  for (const key of transactionalTemplateKeys) {
    const payload = basePayload() as Record<string, unknown>;
    if (key.startsWith("transfer_")) Object.assign(payload, transferPayload());
    if (key === "tax_document_issued") {
      payload.officialTaxDocument = {
        status: "accepted",
        documentType: "Boleta electrónica",
        folio: "12345",
        downloadUrl: "https://documentos.vinabike.cl/dte/secure-token",
      };
    }
    if (key === "payment_voucher_available") {
      payload.officialPaymentVoucher = {
        provider: "Mercado Pago",
        status: "approved",
        operationId: "MP-OP-001",
        issuedAt: "2026-07-18T18:00:00.000Z",
        amount: 24990,
        currency: "CLP",
        fiscalValidity: "voucher_valid_as_boleta",
        downloadUrl: "https://documentos.vinabike.cl/vouchers/secure-token",
      };
    }
    if (key === "mercadopago_payment_voucher_available") {
      payload.document = {
        kind: "mercadopago_payment_voucher",
        taxStatus: "not_a_tax_document",
        label: "Comprobante de pago de Mercado Pago · No constituye boleta ni factura",
      };
      payload.mercadoPagoPaymentVoucher = {
        provider: "Mercado Pago",
        providerDocumentId: "payment:MP-OP-001",
        status: "approved",
        operationId: "MP-OP-001",
        issuedAt: "2026-07-18T18:00:00.000Z",
        amount: 24990,
        currency: "CLP",
        fiscalValidity: "not_a_tax_document",
        downloadUrl: "https://www.mercadopago.cl/activities/receipt?payment_id=MP-OP-001",
      };
    }

    const rendered = renderTransactionalEmail({
      templateKey: key,
      templateVersion: 1,
      subject: `Asunto ${key}`,
      payload,
    });
    assert(rendered.html.includes("<!doctype html>"), `${key} has no HTML document`);
    assert(rendered.html.includes("Viña Bike"), `${key} has no store identity`);
    assert(rendered.text.length > 80, `${key} has no useful plain-text fallback`);
    assert(rendered.subject === `Asunto ${key}`, `${key} changed immutable subject`);
    if (key === "payment_voucher_available") {
      assert(
        rendered.html.includes("Ver boleta (voucher)"),
        "verified Mercado Pago voucher action is not identified as the boleta",
      );
    }
    if (key === "mercadopago_payment_voucher_available") {
      assert(
        rendered.html.includes("Ver comprobante de pago"),
        "Mercado Pago receipt action is missing",
      );
      assert(
        rendered.html.includes("No constituye boleta ni factura"),
        "non-fiscal Mercado Pago receipt is not explicitly labelled",
      );
      assert(
        !rendered.html.includes("Válido como boleta"),
        "non-fiscal Mercado Pago receipt was mislabeled as a boleta",
      );
    }
  }
});

Deno.test("only stock confirmation and its reminder supply the bank details", () => {
  for (const key of [
    "order_received",
    "transfer_stock_missing",
    "transfer_stock_confirmed",
    "transfer_reminder",
    "payment_confirmed",
    "ready_for_pickup",
  ] as const) {
    const asks = key === "transfer_stock_confirmed" || key === "transfer_reminder";
    const payload = transferPayload();
    if (key === "payment_confirmed" || key === "ready_for_pickup") {
      payload.order.paymentStatus = "paid";
    }
    const rendered = renderTransactionalEmail({
      templateKey: key,
      templateVersion: 1,
      subject: "Un asunto del editor · WEB-TEST-001",
      payload,
    });
    assert(rendered.html.includes("Un asunto del editor</h1>"), "subject was not reused");
    assert(rendered.html.includes("Su mensaje del editor &lt;saludo&gt;"), "HTML escaped");
    assert(rendered.text.includes(payload.transfer.body), "text not retained");
    for (const output of [rendered.html, rendered.text]) {
      assert(!/\b(tu|te|responde|envía|realiza)\b/i.test(output), "informal copy");
      for (const value of ["Banco del editor", "000123", "comprobante@example.invalid", "Total a pagar"]) {
        assert(output.includes(value) === asks, key + " " + value);
      }
    }
    if (asks) {
      for (const value of ["Tienda &amp; Taller", "Cuenta corriente", "1234567-8", "&lt;adicional&gt;"]) {
        assert(rendered.html.includes(value), "missing or unescaped " + value);
      }
      assert(rendered.text.includes("Despacho a domicilio"), "shipping not explained");
      assert(rendered.text.includes("24.990"), "total including shipping");
    }
  }
});

Deno.test("stock confirmation rejects incomplete or no longer payable snapshots", () => {
  for (const invalid of [
    { transfer: undefined },
    { transfer: { ...transferPayload().transfer, subject: "" } },
    { transfer: { ...transferPayload().transfer, body: "" } },
    { transfer: { ...transferPayload().transfer, contactEmail: "" } },
    { transfer: { ...transferPayload().transfer, accountNumber: "" } },
    { order: { ...transferPayload().order, paymentStatus: "paid" } },
    { order: { ...transferPayload().order, status: "cancelled" } },
  ]) {
    try {
      renderTransactionalEmail({
        templateKey: "transfer_stock_confirmed",
        templateVersion: 1,
        subject: "Su pedido está confirmado",
        payload: { ...transferPayload(), ...invalid },
      });
      throw new Error("rendered an invalid confirmation");
    } catch (error) {
      assert(error instanceof TemplateRenderError, "missing template validation");
    }
  }
});

Deno.test("the customer reads until when it is set aside, in the shop's time", () => {
  for (const key of ["transfer_stock_confirmed", "transfer_reminder"] as const) {
    const payload = transferPayload();
    const render = (reservedUntil?: string) =>
      renderTransactionalEmail({
        templateKey: key,
        templateVersion: 1,
        subject: "Su pedido sigue apartado",
        payload: { ...payload, transfer: { ...payload.transfer, reservedUntil } },
      });
    const dated = render("2026-12-24T14:30:00.000Z");
    for (const output of [dated.html, dated.text]) {
      assert(output.includes("Apartado hasta"), key + " has no deadline");
      assert(/jueves,? 24 de diciembre a las 11:30/.test(output), key + " is not in the shop's time");
    }
    // Nothing set aside, nothing promised.
    assert(!render().html.includes("Apartado hasta"), key + " invents a deadline");
  }
});

Deno.test("order receipt is clearly labelled as non-tax", () => {
  const rendered = renderTransactionalEmail({
    templateKey: "order_received",
    templateVersion: 1,
    subject: "Pedido recibido",
    payload: basePayload(),
  });
  assert(
    rendered.html.includes("No constituye documento tributario"),
    "HTML must label the order receipt as non-tax",
  );
  assert(
    rendered.text.includes("No constituye documento tributario"),
    "plain text must label the order receipt as non-tax",
  );
});

Deno.test("customer-controlled values are HTML escaped", () => {
  const payload = basePayload();
  payload.customer.name = '<img src=x onerror="alert(1)">';
  payload.items[0].name = "<script>alert(1)</script>";
  const rendered = renderTransactionalEmail({
    templateKey: "order_received",
    templateVersion: 1,
    subject: "Pedido recibido",
    payload,
  });
  assert(!rendered.html.includes("<script>"), "script tag was not escaped");
  assert(!rendered.html.includes("<img src=x"), "customer HTML was not escaped");
  assert(rendered.html.includes("&lt;script&gt;"), "escaped product value is missing");
});

Deno.test("unsafe tracking links are never rendered as actions", () => {
  const payload = basePayload();
  for (
    const unsafeUrl of [
      "javascript:alert(1)",
      "https://usuario:secreto@tracking.example.com/pedido",
      "https://tracking.example.com/pedido#token-secreto",
    ]
  ) {
    payload.store.storeUrl = unsafeUrl;
    payload.order.trackingUrl = unsafeUrl;
    const rendered = renderTransactionalEmail({
      templateKey: "shipped",
      templateVersion: 1,
      subject: "Enviado",
      payload,
    });
    assert(!rendered.html.includes(unsafeUrl), "unsafe URL reached the HTML");
    assert(!rendered.text.includes(unsafeUrl), "unsafe URL reached plain text");
  }
});

Deno.test("tax document email rejects internal invoice data", () => {
  let rejected = false;
  try {
    renderTransactionalEmail({
      templateKey: "tax_document_issued",
      templateVersion: 1,
      subject: "Factura",
      payload: {
        ...basePayload(),
        officialTaxDocument: { status: "internal", documentType: "Factura", folio: "FV-001" },
      },
    });
  } catch (error) {
    rejected = error instanceof TemplateRenderError;
  }
  assert(rejected, "internal invoices must not render as an official tax document email");
});

Deno.test("payment voucher email rejects an ordinary Mercado Pago status", () => {
  let rejected = false;
  try {
    renderTransactionalEmail({
      templateKey: "payment_voucher_available",
      templateVersion: 1,
      subject: "Comprobante",
      payload: {
        ...basePayload(),
        officialPaymentVoucher: {
          provider: "Mercado Pago",
          status: "approved",
          operationId: "MP-OP-001",
          amount: 24990,
          currency: "CLP",
        },
      },
    });
  } catch (error) {
    rejected = error instanceof TemplateRenderError;
  }
  assert(rejected, "a payment status alone must not render as a fiscal voucher");
});

Deno.test("non-fiscal Mercado Pago receipt rejects fiscal labels and unsafe links", () => {
  for (
    const voucher of [
      {
        provider: "Mercado Pago",
        status: "approved",
        operationId: "MP-OP-001",
        issuedAt: "2026-07-18T18:00:00.000Z",
        amount: 24990,
        currency: "CLP",
        fiscalValidity: "voucher_valid_as_boleta",
        downloadUrl: "https://www.mercadopago.cl/receipt",
      },
      {
        provider: "Mercado Pago",
        status: "approved",
        operationId: "MP-OP-001",
        issuedAt: "2026-07-18T18:00:00.000Z",
        amount: 24990,
        currency: "CLP",
        fiscalValidity: "not_a_tax_document",
        downloadUrl: "https://user:secret@www.mercadopago.cl/receipt",
      },
    ]
  ) {
    let rejected = false;
    try {
      renderTransactionalEmail({
        templateKey: "mercadopago_payment_voucher_available",
        templateVersion: 1,
        subject: "Comprobante",
        payload: {
          ...basePayload(),
          mercadoPagoPaymentVoucher: voucher,
        },
      });
    } catch (error) {
      rejected = error instanceof TemplateRenderError;
    }
    assert(rejected, "unsafe or fiscalized payment receipt must not render");
  }
});

Deno.test("templates ignore internal notes and unsupported payload fields", () => {
  const payload = { ...basePayload(), internalNotes: "NO EXPONER ESTO" };
  const rendered = renderTransactionalEmail({
    templateKey: "processing",
    templateVersion: 1,
    subject: "Preparando",
    payload,
  });
  assert(!rendered.html.includes("NO EXPONER ESTO"), "internal notes leaked into HTML");
  assert(!rendered.text.includes("NO EXPONER ESTO"), "internal notes leaked into text");
});

// WEB-26-00021 (2026-10-12): the order email listed the products at $11.000
// and a total of $17.990, with the $6.990 delivery nowhere.
function deliveredOrderPayload(paymentStatus: string) {
  const payload = basePayload();
  return {
    ...payload,
    order: {
      ...payload.order,
      status: "pending",
      paymentStatus,
      deliveryType: "shipping",
      subtotal: 9244,
      shippingCost: 6990,
      total: 17990,
    },
    items: [{ name: "Pata de cabra", quantity: 1, subtotal: 11000 }],
  };
}

Deno.test("an order email explains its total with the delivery line", () => {
  const rendered = renderTransactionalEmail({
    templateKey: "order_received",
    templateVersion: 1,
    subject: "Recibimos tu pedido",
    payload: deliveredOrderPayload("pending"),
  });
  for (const body of [rendered.html, rendered.text]) {
    assert(body.includes("Productos"), "the products line is missing");
    assert(body.includes("Despacho a domicilio"), "the delivery line is missing");
    assert(body.includes("6.990"), "the delivery amount is missing");
    assert(body.includes("17.990"), "the total is missing");
    assert(body.includes("Total a pagar"), "an unpaid order must not read as paid");
    assert(
      body.includes("Pendiente de confirmación"),
      "the order email must say the payment is not confirmed yet",
    );
    assert(!body.includes("Total pagado"), "an unpaid order read as paid");
  }
  const productsAt = rendered.text.indexOf("Productos: ");
  assert(
    rendered.text.slice(productsAt, productsAt + 30).includes("11.000"),
    "products must be the total without the delivery",
  );
});

Deno.test("the payment email says the total was paid", () => {
  const rendered = renderTransactionalEmail({
    templateKey: "payment_confirmed",
    templateVersion: 1,
    subject: "Pago confirmado",
    payload: deliveredOrderPayload("paid"),
  });
  assert(rendered.text.includes("Total pagado"), "paid total label is missing");
  assert(rendered.text.includes("Despacho a domicilio"), "delivery line is missing");
  assert(!rendered.text.includes("Total a pagar"), "a paid order still reads unpaid");
  // It is the purchase confirmation: a Mercado Pago customer hears nothing
  // before it (20261201120000).
  assert(rendered.text.includes("Gracias por tu compra"), "it does not confirm the purchase");
  assert(rendered.text.includes("Pata de cabra"), "the products are missing");
});

Deno.test("a pickup order says pickup costs nothing", () => {
  const payload = basePayload();
  const rendered = renderTransactionalEmail({
    templateKey: "order_received",
    templateVersion: 1,
    subject: "Recibimos tu pedido",
    payload: { ...payload, order: { ...payload.order, deliveryType: "pickup" } },
  });
  assert(rendered.text.includes("Retiro en tienda: Sin costo"), "pickup line is missing");
  assert(!rendered.text.includes("Despacho a domicilio"), "pickup shows delivery");
});

// 2026-10-13: the shipped email is built from the shipping receipt the shop
// registers (carrier, service, code, admission) and the delivery address.
function shippedPayload() {
  const payload = basePayload();
  return {
    ...payload,
    store: {
      ...payload.store,
      brandColor: "#123F68",
      headingFont: "Oswald",
      bodyFont: "Barlow",
    },
    order: {
      ...payload.order,
      status: "shipped",
      deliveryType: "shipping",
      shippingCost: 6990,
      total: 17990,
      trackingCarrier: "Correos de Chile",
      trackingNumber: "770000000001",
      trackingUrl: "https://www.correos.cl/web/guest/seguimiento-en-linea",
    },
    shipment: {
      carrier: "Correos de Chile",
      carrierCode: "correos_chile",
      service: "Paquete Express AM",
      trackingNumber: "770000000001",
      trackingUrl: "https://www.correos.cl/web/guest/seguimiento-en-linea",
      admittedAt: "2026-10-13T20:43:00+00:00",
    },
    delivery: {
      name: "Cliente Prueba",
      addressLine1: "Calle Inventada 123",
      city: "Comuna Inventada",
    },
  };
}

Deno.test("the shipped email shows the carrier, the code and how to follow it", () => {
  const rendered = renderTransactionalEmail({
    templateKey: "shipped",
    templateVersion: 1,
    subject: "Tu pedido va en camino",
    payload: shippedPayload(),
  });
  for (const body of [rendered.html, rendered.text]) {
    assert(body.includes("Correos de Chile"), "carrier is missing");
    assert(body.includes("Paquete Express AM"), "service is missing");
    assert(body.includes("770000000001"), "tracking number is missing");
    assert(body.includes("Calle Inventada 123"), "delivery address is missing");
    assert(body.includes("Comuna Inventada"), "delivery city is missing");
    assert(body.includes("17:43"), "admission time is not in the store timezone");
    assert(
      body.includes("pégalo en la página de seguimiento de Correos de Chile"),
      "a generic tracking page needs the paste-the-code hint",
    );
    assert(body.includes("Total pagado"), "the shipped email must show what was paid");
  }
  assert(
    rendered.html.includes("Seguir mi envío"),
    "tracking button is missing",
  );
  assert(rendered.html.includes("En camino"), "the progress steps are missing");
  assert(rendered.html.includes("#123F68"), "the email does not wear the site brand color");
  assert(rendered.html.includes("family=Oswald"), "the site heading font is not loaded");
});

Deno.test("a tracking link that already carries the code needs no paste hint", () => {
  const payload = shippedPayload();
  payload.shipment.trackingUrl = "https://www.starken.cl/seguimiento?codigo=770000000001";
  const rendered = renderTransactionalEmail({
    templateKey: "shipped",
    templateVersion: 1,
    subject: "Enviado",
    payload,
  });
  assert(!rendered.text.includes("pégalo"), "deep link still shows the paste hint");
});

Deno.test("a light brand color keeps the hero text dark and readable", () => {
  const payload = shippedPayload();
  payload.store.brandColor = "#F5D547";
  const rendered = renderTransactionalEmail({
    templateKey: "shipped",
    templateVersion: 1,
    subject: "Enviado",
    payload,
  });
  assert(
    rendered.html.includes('color:#13212C;">Tu pedido va en camino'),
    "white text on a light brand color would be unreadable",
  );
});

Deno.test("brand values that are not plain colors or font names are ignored", () => {
  const payload = shippedPayload();
  (payload.store as Record<string, unknown>).brandColor = "red;background:url(x)";
  (payload.store as Record<string, unknown>).headingFont = "Oswald'}</style><script>";
  const rendered = renderTransactionalEmail({
    templateKey: "shipped",
    templateVersion: 1,
    subject: "Enviado",
    payload,
  });
  assert(!rendered.html.includes("url(x)"), "unsafe brand color reached the HTML");
  assert(!rendered.html.includes("<script>"), "unsafe font name reached the HTML");
});

Deno.test("a line the supplier brings says its dispatch time, never «a pedido»", () => {
  const payload = basePayload();
  payload.items = [
    { name: "Producto de prueba", quantity: 1, subtotal: 24990 },
    {
      name: "Cadena SRAM 12v",
      quantity: 2,
      subtotal: 61980,
      leadDaysMin: 3,
      leadDaysMax: 5,
    } as { name: string; quantity: number; subtotal: number },
  ];
  const rendered = renderTransactionalEmail({
    templateKey: "order_received",
    templateVersion: 1,
    subject: "Pedido recibido",
    payload,
  });
  assert(
    rendered.html.includes("Despacho en 3 a 5 días hábiles"),
    "HTML must say the dispatch time of the line the supplier brings",
  );
  assert(
    rendered.text.includes("Cadena SRAM 12v × 2: $61.980 (Despacho en 3 a 5 días hábiles)") ||
      rendered.text.includes("(Despacho en 3 a 5 días hábiles)"),
    "plain text must say the dispatch time too",
  );
  assert(
    (rendered.html.match(/Despacho en/g) ?? []).length === 1,
    "a line on the shelf has no dispatch time",
  );
  assert(!/a pedido/i.test(rendered.html), "the email never says «a pedido»");
});

Deno.test("an order email greets with the name the customer chose, or the name it has", () => {
  const chosen = basePayload() as Record<string, unknown>;
  chosen.customer = { name: "María José Lara Soto", greeting: "María José" };
  const greeted = renderTransactionalEmail({
    templateKey: "order_received",
    templateVersion: 1,
    subject: "Pedido recibido",
    payload: chosen,
  });
  assert(greeted.html.includes("Hola María José,"), "the chosen greeting");
  assert(!greeted.html.includes("Hola María José Lara Soto,"), "not the whole name");
  const before = renderTransactionalEmail({
    templateKey: "order_received",
    templateVersion: 1,
    subject: "Pedido recibido",
    payload: basePayload(),
  });
  assert(before.html.includes("Hola Cliente Prueba,"), "an order queued before the change keeps its name");
});
