import {
  defaultWhatsAppTemplates,
  reviewRequestV2TemplateName,
  workshopChangeApprovalTemplateName,
  workshopChangeNoticeTemplateName,
  workshopDeliveredPdfTemplateName,
  workshopDeliveredPdfV3TemplateName,
  workshopMaintenanceTemplateName,
  workshopNoticeClaimUrl,
  workshopNoticeFooter,
  workshopNoticeTemplateNames,
  workshopNoticeV2TemplateNames,
  workshopPartLateTemplateName,
  workshopPartOrderedTemplateName,
  workshopPickupReminderTemplateName,
  workshopQuotePdfTemplateName,
  workshopQuoteReminderTemplateName,
  workshopReadyV3TemplateName,
  workshopReadyV5TemplateName,
  workshopReceptionPdfTemplateName,
  workshopReceptionPdfV2TemplateName,
  workshopReceptionSignedTemplateName,
  workshopReleasedTemplateName,
  workshopStorageNoticeTemplateName,
} from "./whatsapp_templates.ts";

function assert(condition: unknown, message: string): asserts condition {
  if (!condition) throw new Error(message);
}

const migration = await Deno.readTextFile(
  new URL("../../migrations/20261105130000_workshop_customer_notices.sql", import.meta.url),
);

// La base manda estos avisos con el texto aprobado escrito a mano: si el
// catálogo y la migración dejaran de decir lo mismo, la bandeja guardaría un
// texto que el cliente nunca recibió.
Deno.test("the text the database writes is the approved body of each workshop template", () => {
  for (const name of workshopNoticeTemplateNames) {
    const template = defaultWhatsAppTemplates.find((item) => item.name === name);
    assert(template, `${name} is in the catalog`);
    assert(
      template.category === "UTILITY" && template.language === "es_CL",
      `${name} is a utility template in es_CL`,
    );
    const asFormat = template.body.replace(/\{\{\d+\}\}/g, "%s");
    assert(migration.includes(`'${asFormat}'`), `${name}: the migration writes «${asFormat}»`);
    const parameters = new Set(template.body.match(/\{\{\d+\}\}/g) ?? []);
    assert(parameters.size === template.examples.length, `${name}: one example per parameter`);
    assert(
      !/^\{\{\d+\}\}|\{\{\d+\}\}$/.test(template.body),
      `${name}: Meta refuses a body that starts or ends with a parameter`,
    );
    assert(migration.includes(`'${name}'`), `${name} is the template the database picks`);
  }
});

Deno.test("the older templates the database falls back to keep their approved text", () => {
  for (const name of ["seguimiento_presupuesto_bicicleta", "bicicleta_lista_retiro"]) {
    const template = defaultWhatsAppTemplates.find((item) => item.name === name);
    assert(template, `${name} is in the catalog`);
    const asFormat = template.body.replace(/\{\{\d+\}\}/g, "%s");
    assert(migration.includes(`'${asFormat}'`), `${name}: the migration writes «${asFormat}»`);
  }
});

const withButtons = await Deno.readTextFile(
  new URL("../../migrations/20261107120000_workshop_notices_with_buttons.sql", import.meta.url),
);

// Las plantillas con botón (20261107120000): la base escribe el mismo cuerpo
// que Meta aprueba, sin el link, y manda el código o el lugar de Google como
// sufijo del botón. Si dejaran de calzar, el cliente vería un texto y la
// bandeja otro.
Deno.test("the button notices write their approved body and carry a link button", () => {
  for (const name of [...workshopNoticeV2TemplateNames, reviewRequestV2TemplateName]) {
    const template = defaultWhatsAppTemplates.find((item) => item.name === name);
    assert(template, `${name} is in the catalog`);
    assert(
      template.category === "UTILITY" && template.language === "es_CL",
      `${name} is a utility template in es_CL`,
    );
    const asFormat = template.body.replace(/\{\{\d+\}\}/g, "%s");
    assert(withButtons.includes(`'${asFormat}'`), `${name}: the migration writes «${asFormat}»`);
    assert(!/https?:\/\//.test(template.body), `${name}: no link in the text`);
    assert(template.footer === workshopNoticeFooter, `${name}: the workshop footer`);
    const buttons = template.buttons ?? [];
    assert(
      buttons.length === 1 && buttons[0].type === "URL" && buttons[0].url.endsWith("{{1}}"),
      `${name}: one link button with its suffix`,
    );
    assert(withButtons.includes(`'${name}'`), `${name} is a template the database picks`);
  }
  for (const name of workshopNoticeV2TemplateNames) {
    const template = defaultWhatsAppTemplates.find((item) => item.name === name)!;
    const button = template.buttons![0] as { url: string };
    assert(button.url === workshopNoticeClaimUrl, `${name}: the button opens the customer's page`);
  }
  const ready = defaultWhatsAppTemplates.find((item) => item.name === "taller_lista_v2")!;
  assert(ready.headerLocation === true, "the ready notice brings the map");
  assert(
    withButtons.includes("'type', 'location', 'location', v_location"),
    "the database sends the map with the ready notice",
  );
});

const withDocuments = await Deno.readTextFile(
  new URL("../../migrations/20261107130000_workshop_notice_documents.sql", import.meta.url),
);

// Las plantillas con el PDF arriba (20261107130000): la base escribe el
// cuerpo aprobado y deja el PDF a la tienda; el presupuesto aprueba con su
// primera respuesta rápida.
Deno.test("the PDF notices write their approved body and leave the PDF to the store", () => {
  for (const name of [workshopQuotePdfTemplateName, workshopDeliveredPdfTemplateName]) {
    const template = defaultWhatsAppTemplates.find((item) => item.name === name);
    assert(template, `${name} is in the catalog`);
    assert(template.header?.serverDocument === "workshop_notice", `${name}: the store draws the PDF`);
    assert(template.header?.format === "DOCUMENT", `${name}: a document header`);
    const asFormat = template.body.replace(/\{\{\d+\}\}/g, "%s");
    assert(withDocuments.includes(`'${asFormat}'`), `${name}: the migration writes «${asFormat}»`);
    assert(!/https?:\/\//.test(template.body), `${name}: no link in the text`);
    assert(template.footer === workshopNoticeFooter, `${name}: the workshop footer`);
    assert(withDocuments.includes(`'${name}'`), `${name} is a template the database picks`);
  }
  const quote = defaultWhatsAppTemplates.find((item) => item.name === workshopQuotePdfTemplateName)!;
  assert(
    quote.buttons?.length === 2 &&
      quote.buttons.every((button) => button.type === "QUICK_REPLY") &&
      quote.buttons[0].type === "QUICK_REPLY" && quote.buttons[0].action === "approve_quote",
    "the quote answers with «Aprobar presupuesto» (the approval) and «Tengo una consulta»",
  );
  assert(
    withDocuments.includes("'actionType', 'approve_quote'"),
    "the database asks the sender for the approval card",
  );
  const delivered = defaultWhatsAppTemplates.find((item) =>
    item.name === workshopDeliveredPdfTemplateName
  )!;
  const button = delivered.buttons?.[0];
  assert(
    delivered.buttons?.length === 1 && button?.type === "URL" && button.url === workshopNoticeClaimUrl,
    "the receipt keeps the account button",
  );
});

const utilityOnly = await Deno.readTextFile(
  new URL("../../migrations/20261107140000_workshop_notices_utility_only.sql", import.meta.url),
);

// «Lista para retirar» con palabras de retiro (20261107140000): Meta dejó la
// `_v2` como MARKETING. La `_v3` lleva lo mismo —mapa, horario y botón— y la
// base escribe su cuerpo aprobado.
Deno.test("the ready notice v3 keeps the map and the button with pickup words", () => {
  const v2 = defaultWhatsAppTemplates.find((item) => item.name === "taller_lista_v2")!;
  const v3 = defaultWhatsAppTemplates.find((item) => item.name === workshopReadyV3TemplateName);
  assert(v3, "taller_lista_v3 is in the catalog");
  assert(v3.category === "UTILITY" && v3.language === "es_CL", "a utility template in es_CL");
  assert(v3.headerLocation === true, "the v3 brings the map");
  assert(!/te esperamos/i.test(v3.body), "no invitation in the text");
  const asFormat = v3.body.replace(/\{\{\d+\}\}/g, "%s");
  assert(utilityOnly.includes(`'${asFormat}'`), `the migration writes «${asFormat}»`);
  assert(utilityOnly.includes("'taller_lista_v3'"), "the database picks the v3");
  assert(
    v3.examples.length === v2.examples.length &&
      v3.examples.every((example, index) => example === v2.examples[index]),
    "the same three parameters as the v2: name, job number and hours",
  );
  assert(v3.footer === workshopNoticeFooter, "the workshop footer");
  const button = v3.buttons?.[0];
  assert(
    v3.buttons?.length === 1 && button?.type === "URL" && button.url === workshopNoticeClaimUrl,
    "the button opens the customer's page",
  );
  assert(
    utilityOnly.includes("coalesce(review.category, 'UTILITY') = 'UTILITY'"),
    "a notice only goes with a template Meta keeps as utility",
  );
});

const humanVoice = await Deno.readTextFile(
  new URL("../../migrations/20261108210000_workshop_notices_human_voice.sql", import.meta.url),
);

// Trato humano (dueño, 2026-11-08): las nuevas nombran la bici en vez del
// número de trabajo y el presupuesto ya no dice el monto. La base escribe en
// la bandeja el mismo cuerpo que Meta aprueba.
Deno.test("the human-voice notices name the bike and the database writes their approved body", () => {
  const names = [
    "taller_recibida_v3",
    "taller_presupuesto_pdf_v2",
    "taller_lista_v4",
    "taller_entregada_pdf_v2",
    "resena_google_v3",
  ];
  for (const name of names) {
    const template = defaultWhatsAppTemplates.find((item) => item.name === name);
    assert(template, `${name} is in the catalog`);
    assert(template.category === "UTILITY" && template.language === "es_CL", `${name}: utility in es_CL`);
    assert(template.examples[1] === "Trek Marlin 7", `${name}: {{2}} is the bike`);
    assert(!/trabajo \{\{|por \{\{/.test(template.body), `${name}: no job number nor amount in the text`);
    assert(!/https?:\/\//.test(template.body), `${name}: no link in the text`);
    assert(template.footer === workshopNoticeFooter, `${name}: the workshop footer`);
    const asFormat = template.body.replace(/\{\{\d+\}\}/g, "%s");
    assert(humanVoice.includes(`'${asFormat}'`), `${name}: the migration writes «${asFormat}»`);
    assert(humanVoice.includes(`'${name}'`), `${name} is a template the database picks`);
  }
  const quote = defaultWhatsAppTemplates.find((item) => item.name === "taller_presupuesto_pdf_v2")!;
  assert(quote.header?.format === "DOCUMENT" && quote.header.serverDocument === "workshop_notice",
    "the quote keeps its PDF");
  assert(
    quote.buttons?.length === 2 && quote.buttons[0].type === "QUICK_REPLY" &&
      quote.buttons[0].action === "approve_quote" && quote.buttons[1].text === "Tengo una consulta",
    "the quote keeps «Aprobar presupuesto» and «Tengo una consulta»",
  );
  assert(quote.examples.length === 2, "the quote has no amount parameter");
  const ready = defaultWhatsAppTemplates.find((item) => item.name === "taller_lista_v4")!;
  assert(ready.headerLocation === true && !/te esperamos/i.test(ready.body),
    "the ready notice keeps the map and no invitation");
  const delivered = defaultWhatsAppTemplates.find((item) => item.name === "taller_entregada_pdf_v2")!;
  assert(delivered.header?.format === "DOCUMENT", "the receipt keeps its PDF");
});

const quoteReview = await Deno.readTextFile(
  new URL("../../migrations/20261202200000_whatsapp_quote_review_step.sql", import.meta.url),
);

// El presupuesto en dos toques (dueño, 2026-12-02, lienzo «Presupuesto por
// WhatsApp»): «Revisar y aprobar» sólo pide el resumen; aprueba «Sí, apruebo».
// La base escribe en la bandeja el mismo cuerpo que Meta aprueba.
Deno.test("the two-tap quote asks for the summary and the database writes its approved body", () => {
  const quote = defaultWhatsAppTemplates.find((item) => item.name === "taller_presupuesto_pdf_v3");
  assert(quote, "taller_presupuesto_pdf_v3 is in the catalog");
  assert(quote.category === "UTILITY" && quote.language === "es_CL", "utility in es_CL");
  assert(
    quote.examples[1] === "Trek Marlin 7" && quote.examples[2] === "$59.990",
    "{{2}} is the bike and {{3}} the total",
  );
  assert(quote.footer === workshopNoticeFooter, "the workshop footer");
  assert(
    quote.header?.format === "DOCUMENT" && quote.header.serverDocument === "workshop_notice",
    "the quote keeps its PDF",
  );
  const [review, question] = quote.buttons ?? [];
  assert(
    quote.buttons?.length === 2 && review?.type === "QUICK_REPLY" &&
      review.text === "Revisar y aprobar" && review.action === "review_quote",
    "«Revisar y aprobar» asks for the summary instead of approving",
  );
  assert(
    question?.type === "QUICK_REPLY" && question.text === "Tengo una consulta" &&
      question.action === undefined,
    "«Tengo una consulta» only answers",
  );
  const asFormat = quote.body.replace(/\{\{\d+\}\}/g, "%s");
  assert(quoteReview.includes(`'${asFormat}'`), `the migration writes «${asFormat}»`);
  assert(
    quoteReview.includes("then 'review_quote' else 'approve_quote' end"),
    "the database sends the v3 with review_quote",
  );
});

const quotePointsToPdf = await Deno.readTextFile(
  new URL("../../migrations/20261202220000_whatsapp_quote_pdf_v4_points_to_the_pdf.sql", import.meta.url),
);

// WhatsApp muestra el archivo arriba sin ícono (dueño, 2026-12-02: «no queda
// claro dónde apretar»). La v4 es la v3 con un texto que dice dónde está.
Deno.test("the quote v4 says where the PDF is and keeps the two-tap buttons", () => {
  const v3 = defaultWhatsAppTemplates.find((item) => item.name === "taller_presupuesto_pdf_v3")!;
  const v4 = defaultWhatsAppTemplates.find((item) => item.name === "taller_presupuesto_pdf_v4");
  assert(v4, "taller_presupuesto_pdf_v4 is in the catalog");
  assert(
    v4.body.startsWith("Hola {{1}}, en la parte de arriba de este mensaje te dejamos el presupuesto") &&
      v4.body.includes("Al tocar el PDF"),
    "the text points to the PDF above the message",
  );
  assert(
    JSON.stringify(v4.buttons) === JSON.stringify(v3.buttons) &&
      JSON.stringify(v4.header) === JSON.stringify(v3.header) &&
      JSON.stringify(v4.examples) === JSON.stringify(v3.examples) &&
      v4.footer === v3.footer && v4.category === "UTILITY" && v4.language === "es_CL",
    "everything else is the v3",
  );
  const asFormat = v4.body.replace(/\{\{\d+\}\}/g, "%s");
  assert(quotePointsToPdf.includes(`'${asFormat}'`), `the migration writes «${asFormat}»`);
  assert(
    quotePointsToPdf.includes(
      "when v_template in ('taller_presupuesto_pdf_v3', 'taller_presupuesto_pdf_v4')",
    ),
    "the database sends the v4 with review_quote too",
  );
});

const releasedAndReminders = await Deno.readTextFile(
  new URL("../../migrations/20261209100000_workshop_notices_released_and_reminders.sql", import.meta.url),
);

// B6.1 y B6.2 (creadas en Meta el 2026-12-09): la base escribe en la bandeja
// el mismo cuerpo que quedó en Meta. Las dos con mapa llevan «Ver mi
// trabajo»; el recordatorio del presupuesto, los botones del presupuesto.
Deno.test("the released notice and the reminders write the text submitted to Meta", () => {
  for (
    const name of [
      workshopReleasedTemplateName,
      workshopQuoteReminderTemplateName,
      workshopPickupReminderTemplateName,
    ]
  ) {
    const template = defaultWhatsAppTemplates.find((item) => item.name === name);
    assert(template, `${name} is in the catalog`);
    assert(template.category === "UTILITY" && template.language === "es_CL", `${name}: utility in es_CL`);
    assert(template.footer === workshopNoticeFooter, `${name}: the workshop footer`);
    assert(template.examples[1] === "Trek Marlin 7", `${name}: {{2}} is the bike`);
    const asFormat = template.body.replace(/\{\{\d+\}\}/g, "%s");
    assert(
      releasedAndReminders.includes(`'${asFormat}'`),
      `${name}: the migration writes «${asFormat}»`,
    );
    assert(releasedAndReminders.includes(`'${name}'`), `${name} is a template the database picks`);
  }
  for (const name of [workshopReleasedTemplateName, workshopPickupReminderTemplateName]) {
    const template = defaultWhatsAppTemplates.find((item) => item.name === name)!;
    assert(template.headerLocation === true, `${name}: the map of the workshop`);
    const [button] = template.buttons ?? [];
    assert(
      template.buttons?.length === 1 && button.type === "URL" &&
        button.text === "Ver mi trabajo" && button.url === workshopNoticeClaimUrl,
      `${name}: «Ver mi trabajo» opens the customer's account`,
    );
  }
  const reminder = defaultWhatsAppTemplates.find((item) =>
    item.name === workshopQuoteReminderTemplateName
  )!;
  const quote = defaultWhatsAppTemplates.find((item) => item.name === "taller_presupuesto_pdf_v4")!;
  assert(
    JSON.stringify(reminder.buttons) === JSON.stringify(quote.buttons),
    "the quote reminder keeps «Revisar y aprobar» and «Tengo una consulta»",
  );
  assert(
    releasedAndReminders.includes("'taller_presupuesto_recordatorio_v1')\n            then 'review_quote'"),
    "the database sends the quote reminder with review_quote",
  );
});

// B3.3: los dos avisos de un cambio, tal como quedaron en Meta.
Deno.test("the change templates keep the text submitted to Meta", () => {
  const approval = defaultWhatsAppTemplates.find((item) =>
    item.name === workshopChangeApprovalTemplateName
  );
  const notice = defaultWhatsAppTemplates.find((item) =>
    item.name === workshopChangeNoticeTemplateName
  );
  assert(approval && notice, "both change templates are in the catalog");
  for (const template of [approval, notice]) {
    assert(
      template.category === "UTILITY" && template.language === "es_CL",
      `${template.name}: utility in es_CL`,
    );
    assert(
      template.headerText === "Actualización de tu servicio",
      `${template.name}: the title Meta needed to read it as a service update`,
    );
    assert(template.footer === workshopNoticeFooter, `${template.name}: the workshop footer`);
    const parameters = new Set(template.body.match(/\{\{\d+\}\}/g) ?? []);
    assert(
      parameters.size === 4 && template.examples.length === 4,
      `${template.name}: one example per parameter`,
    );
  }
  assert(
    JSON.stringify(approval.buttons?.map((button) => button.text)) ===
      JSON.stringify(["Sí, háganlo", "No, gracias", "Tengo una consulta"]),
    "the approval asks yes, no or a question",
  );
  assert(
    JSON.stringify(notice.buttons?.map((button) => button.text)) ===
      JSON.stringify(["Tengo una consulta"]),
    "the notice only offers a question",
  );
});

const maintenance = await Deno.readTextFile(
  new URL("../../migrations/20261218015000_the_customer_asks_to_be_reminded.sql", import.meta.url),
);

// El aviso de mantención que pide el cliente: el comprobante pregunta y, meses
// después, sale el aviso. La base escribe en la bandeja los mismos cuerpos, y
// reconoce cada botón por su texto.
Deno.test("the receipt asks and the reminder answers with the text submitted to Meta", () => {
  const receipt = defaultWhatsAppTemplates.find((item) =>
    item.name === workshopDeliveredPdfV3TemplateName
  );
  const reminder = defaultWhatsAppTemplates.find((item) =>
    item.name === workshopMaintenanceTemplateName
  );
  assert(receipt && reminder, "both are in the catalog");
  for (const template of [receipt, reminder]) {
    assert(
      template.category === "UTILITY" && template.language === "es_CL" &&
        template.allowCategoryChange === false,
      `${template.name}: utility in es_CL, or not at all`,
    );
    assert(template.footer === workshopNoticeFooter, `${template.name}: the workshop footer`);
    const asFormat = template.body.replace(/\{\{\d+\}\}/g, "%s").replaceAll("\n", "\\n");
    assert(maintenance.includes(`'${asFormat}'`), `${template.name}: the migration writes «${asFormat}»`);
    assert(maintenance.includes(`'${template.name}'`), `${template.name} is picked by the database`);
  }
  const before = defaultWhatsAppTemplates.find((item) => item.name === "taller_entregada_pdf_v2")!;
  assert(receipt.body.startsWith(before.body), "the receipt says the same, and then asks");
  assert(
    JSON.stringify(receipt.header) === JSON.stringify(before.header),
    "it keeps its PDF",
  );
  const [yes, account] = receipt.buttons ?? [];
  assert(
    receipt.buttons?.length === 2 && yes.type === "QUICK_REPLY" && yes.action === undefined &&
      JSON.stringify(account) === JSON.stringify(before.buttons?.[0]),
    "the yes goes first and only answers; the account button stays",
  );
  const plain = (text: string) =>
    text.normalize("NFD").replace(/[\u0300-\u036f]/g, "").toLowerCase();
  for (const button of [yes, ...(reminder.buttons ?? [])]) {
    assert(button.type === "QUICK_REPLY" && button.text.length <= 20, `«${button.text}» fits a button`);
    assert(maintenance.includes(`'${plain(button.text)}'`), `the database knows «${button.text}»`);
  }
  assert(
    reminder.buttons?.some((button) => button.text === "No avisarme más"),
    "every reminder says how to stop them",
  );
});

const partDates = await Deno.readTextFile(
  new URL(
    "../../migrations/20261218032000_the_customer_knows_when_the_part_arrives.sql",
    import.meta.url,
  ),
);

Deno.test("the part notices write the text submitted to Meta, with no number or gender to agree", () => {
  for (const name of [workshopPartOrderedTemplateName, workshopPartLateTemplateName]) {
    const template = defaultWhatsAppTemplates.find((item) => item.name === name);
    assert(template, `${name} is in the catalog`);
    assert(
      template.category === "UTILITY" && template.language === "es_CL" &&
        template.allowCategoryChange === false,
      `${name}: utility in es_CL, or not at all`,
    );
    assert(template.footer === workshopNoticeFooter, `${name}: the workshop footer`);
    const asFormat = template.body.replace(/\{\{\d+\}\}/g, "%s");
    assert(partDates.includes(`'${asFormat}'`), `${name}: the migration writes «${asFormat}»`);
    assert(partDates.includes(`'${name}'`), `${name} is picked by the database`);
    assert(
      template.body.match(/\{\{\d+\}\}/g)?.join("") === "{{1}}{{2}}{{3}}{{4}}",
      `${name}: name, bike, part and day, in order`,
    );
    // «las pastillas» y «el volante» caben igual.
    assert(template.body.includes("esperando {{3}}"), `${name}: the part is what the shop waits for`);
  }
});

// La recepción que el cliente acepta (20261224020000): cada texto que escribe la base es el que
// se mandó a Meta, y el botón acepta con su propia clave.
Deno.test("the reception, its signed copy, the pickup date and the storage notice say one text", async () => {
  // El aviso del bodegaje tiene su texto en la migración que le cambió la plantilla.
  const reception = (await Promise.all([
    "20261224020000_the_customer_accepts_the_reception.sql",
    "20261224050000_the_storage_notice_is_a_service.sql",
    "20261224080000_the_customer_signs_from_whatsapp.sql",
  ].map((file) => Deno.readTextFile(new URL(`../../migrations/${file}`, import.meta.url))))).join("\n");
  for (
    const name of [
      workshopReceptionPdfTemplateName,
      workshopReceptionPdfV2TemplateName,
      workshopReceptionSignedTemplateName,
      workshopReadyV5TemplateName,
      workshopStorageNoticeTemplateName,
    ]
  ) {
    const template = defaultWhatsAppTemplates.find((item) => item.name === name);
    assert(template, `${name} is in the catalog`);
    assert(
      template.category === "UTILITY" && template.language === "es_CL" &&
        template.allowCategoryChange === false,
      `${name} is a utility template in es_CL and stays one`,
    );
    const asFormat = template.body.replace(/\{\{\d+\}\}/g, "%s");
    assert(reception.includes(`'${asFormat}'`), `${name}: the migration writes «${asFormat}»`);
    const parameters = new Set(template.body.match(/\{\{\d+\}\}/g) ?? []);
    assert(parameters.size === template.examples.length, `${name}: one example per parameter`);
    assert(
      !/^\{\{\d+\}\}|\{\{\d+\}\}[.]?$/.test(template.body),
      `${name}: Meta refuses a body that starts or ends with a parameter`,
    );
  }
  const received = defaultWhatsAppTemplates.find((item) =>
    item.name === workshopReceptionPdfTemplateName
  )!;
  assert(received.header?.serverDocument === "workshop_notice", "the store draws the reception");
  assert(
    received.buttons?.length === 2 && received.buttons[0].type === "QUICK_REPLY" &&
      received.buttons[0].text === "Acepto las condiciones" &&
      received.buttons[0].action === "accept_reception" &&
      received.buttons[1].type === "QUICK_REPLY" && received.buttons[1].action === undefined,
    "«Acepto las condiciones» accepts and «Tengo una consulta» only talks",
  );
  assert(
    reception.includes("then 'Acepto las condiciones' end"),
    "the PDF names the button of its message",
  );
  assert(reception.includes("'actionType', 'accept_reception'"), "the database asks for its key");

  const signs = defaultWhatsAppTemplates.find((item) =>
    item.name === workshopReceptionPdfV2TemplateName
  )!;
  assert(signs.header?.serverDocument === "workshop_notice", "the store draws it too");
  assert(
    signs.buttons?.length === 2 && signs.buttons[0].type === "QUICK_REPLY" &&
      signs.buttons[0].action === "accept_reception" && signs.buttons[1].type === "URL" &&
      signs.buttons[1].text === "Firmar con el dedo" &&
      signs.buttons[1].url === "https://vinabike.cl/cuenta/firmar#c={{1}}",
    "one tap accepts, and the other opens the page to sign",
  );
  // La base pone el código del enlace en ese lugar, y el PDF nombra el botón.
  assert(
    reception.includes("v_template in ('taller_entregada_pdf_v3', 'taller_recepcion_pdf_v2') then '1' else '0' end"),
    "the link is the second button",
  );
  assert(reception.includes("'sign_button', 'Firmar con el dedo'"), "the PDF names it");
});
