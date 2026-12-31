import { assertEquals } from "https://deno.land/std@0.168.0/testing/asserts.ts";
import {
  CHAT_REVIEW_LOOKUP_ROUNDS,
  type ChatReviewBlock,
  chatReviewCostUsd,
  type ChatReviewMessage,
  chatReviewNextEdits,
  chatReviewNextOutputSchema,
  chatReviewNextSystemPrompt,
  chatReviewOutputSchema,
  chatReviewSystemPrompt,
  chatReviewTools,
  chatReviewUsage,
  parseChatReviewResult,
  parseChatReviewTicket,
  runChatReview,
} from "./chat_review.ts";
import { claudeCallError } from "./claude_stop.ts";

const REVIEW_ID = "9f032600-0000-4000-8000-000000000001";
const MESSAGE_ID = "9f032600-0000-4000-8000-0000000000aa";
const TOKEN = "a".repeat(64);
const TICKET = { reviewId: REVIEW_ID, token: TOKEN };

type Call = { fn: string; args: Record<string, unknown> };

/// Una base de mentira: canjea el boleto, responde las consultas con lo que
/// se le pase y recibe el resultado.
function fakeRpc(redeemed: unknown, lookups: Record<string, unknown> = {}) {
  const calls: Call[] = [];
  const rpc = (fn: string, args: Record<string, unknown>) => {
    calls.push({ fn, args });
    if (fn === "redeem_chat_review") return Promise.resolve({ data: redeemed, error: null });
    if (fn === "chat_review_lookup") {
      const tool = String(args.p_tool);
      if (!(tool in lookups)) return Promise.resolve({ data: null, error: { message: "boom" } });
      return Promise.resolve({ data: lookups[tool], error: null });
    }
    if (fn === "save_chat_review_visits") {
      if (lookups.visitas === "se cae") return Promise.reject(new Error("boom"));
      return Promise.resolve({ data: (args.p_visits as unknown[]).length, error: null });
    }
    return Promise.resolve({
      data: { ok: true, saved: 1, dropped: 0, applied: 1, already_done: 0 },
      error: null,
    });
  };
  return { calls, rpc };
}

const CONTEXT = { review_id: REVIEW_ID, mensajes: [], trabajos: [] };
const USAGE = {
  input_tokens: 5000,
  output_tokens: 1000,
  cache_read_input_tokens: 2000,
  cache_creation_input_tokens: 0,
  cache_creation_1h_input_tokens: 0,
};

function answer(text: string, stop_reason = "end_turn"): ChatReviewMessage {
  return { stop_reason, content: [{ type: "text", text }], usage: USAGE };
}

/// Una vuelta en que Claude razona y pide consultas al ERP.
function asks(...tools: [string, Record<string, unknown>][]): ChatReviewMessage {
  const content: ChatReviewBlock[] = [
    { type: "thinking", thinking: "", signature: "firma" },
    ...tools.map(([name, input], index) => ({
      type: "tool_use",
      id: `toolu_${index + 1}`,
      name,
      input,
    })),
  ];
  return { stop_reason: "tool_use", content, usage: USAGE };
}

const DONE = '{"resumen":"Al día.","visitas":[],"acciones":[]}';

Deno.test("a ticket is a review uuid and 64 hex characters", () => {
  assertEquals(parseChatReviewTicket({ review_id: REVIEW_ID, token: TOKEN }), TICKET);
  assertEquals(parseChatReviewTicket({ review_id: "x", token: TOKEN }), null);
  assertEquals(parseChatReviewTicket({ review_id: REVIEW_ID, token: "abc" }), null);
  assertEquals(parseChatReviewTicket([REVIEW_ID, TOKEN]), null);
  assertEquals(parseChatReviewTicket(null), null);
});

Deno.test("a failed call is filed by status, and a 400 about credits is no balance", () => {
  assertEquals(
    claudeCallError({ status: 400, message: "Your credit balance is too low" }),
    "sin_saldo",
  );
  assertEquals(claudeCallError({ status: 402, message: "" }), "sin_saldo");
  assertEquals(
    claudeCallError({ status: 401, message: "invalid x-api-key" }),
    "clave_invalida",
  );
  assertEquals(claudeCallError({ status: 404, message: "model" }), "modelo_no_disponible");
  assertEquals(claudeCallError({ status: 429, message: "" }), "limite");
  // El tope del mes no es un límite por minuto: se dice con su nombre.
  assertEquals(
    claudeCallError({
      status: 400,
      type: "invalid_request_error",
      apiMessage:
        "You have reached your specified workspace API usage limits. You will regain access on 2027-01-01 at 00:00 UTC.",
    }),
    "tope_mensual",
  );
  assertEquals(
    claudeCallError({
      status: 429,
      type: "rate_limit_error",
      apiMessage: "monthly API usage threshold",
      errorCode: "enforced_spend_limit_reached",
    }),
    "tope_mensual",
  );
  assertEquals(claudeCallError({ status: 529, message: "overloaded" }), "proveedor_caido");
  assertEquals(claudeCallError({ status: 400, message: "bad schema" }), "peticion_invalida");
  assertEquals(claudeCallError(new Error("fetch failed")), "sin_conexion");
});

Deno.test("the cost uses the model's prices and is empty for an unknown model", () => {
  const usage = chatReviewUsage({
    input_tokens: 5000,
    output_tokens: 1000,
    cache_read_input_tokens: 2000,
    cache_creation_input_tokens: 1000,
  });
  // 5000×4 + 1000×20 + 2000×0.2 + 1000×5 = 45 400 por millón.
  assertEquals(chatReviewCostUsd("claude-opus-5-5", usage), 0.0454);
  assertEquals(chatReviewCostUsd("some-other-model", usage), null);
  // Lo escrito para durar una hora cuesta el doble de la entrada: de 5000
  // escritos, 4000 a una hora → 1000×5 + 4000×8 = 37 000 por millón.
  const hour = chatReviewUsage({
    cache_creation_input_tokens: 5000,
    cache_creation: { ephemeral_5m_input_tokens: 1000, ephemeral_1h_input_tokens: 4000 },
  });
  assertEquals(hour.cache_creation_1h_input_tokens, 4000);
  assertEquals(chatReviewCostUsd("claude-opus-5-5", hour), 0.037);
  assertEquals(chatReviewUsage({ input_tokens: -3, output_tokens: "9" }).input_tokens, 0);
});

Deno.test("only an object with a summary and a list of actions is a result", () => {
  assertEquals(parseChatReviewResult('{"resumen":"ok","acciones":[]}'), {
    resumen: "ok",
    acciones: [],
    visitas: [],
  });
  assertEquals(
    parseChatReviewResult(
      '{"resumen":"ok","acciones":[1,{"tipo":"tarea"}],"visitas":["x",{"motivo":"dejar"}]}',
    ),
    { resumen: "ok", acciones: [{ tipo: "tarea" }], visitas: [{ motivo: "dejar" }] },
  );
  assertEquals(parseChatReviewResult('{"acciones":[]}'), null);
  assertEquals(parseChatReviewResult("no es json"), null);
});

Deno.test("every action field is required, so the schema stays strict", () => {
  const item = chatReviewOutputSchema.properties.acciones.items;
  assertEquals([...item.required].sort(), Object.keys(item.properties).sort());
  assertEquals(item.additionalProperties, false);
  assertEquals(chatReviewOutputSchema.additionalProperties, false);
  // Las líneas de un adicional también: nombre, sku, cantidad y precio.
  const line = item.properties.lineas.items;
  assertEquals([...line.required].sort(), Object.keys(line.properties).sort());
  assertEquals(line.additionalProperties, false);
  // Cada acción dice qué muestra el ERP: sin ese dato no se propone.
  assertEquals(item.required.includes("en_el_erp"), true);
  // Y cada visita, quién la dijo y entre qué horas.
  const visit = chatReviewOutputSchema.properties.visitas.items;
  assertEquals([...visit.required].sort(), Object.keys(visit.properties).sort());
  assertEquals(visit.additionalProperties, false);
  assertEquals(
    [...chatReviewOutputSchema.required].sort(),
    Object.keys(chatReviewOutputSchema.properties).sort(),
  );
});

Deno.test("every kind of task and every step the schema allows is explained", () => {
  const item = chatReviewOutputSchema.properties.acciones.items.properties;
  for (const kind of item.tarea_tipo.enum.filter((kind) => kind !== "no_aplica")) {
    assertEquals(chatReviewSystemPrompt.includes(`   - "${kind}": `), true, kind);
  }
  for (const step of item.paso.enum.filter((step) => step !== "no_aplica")) {
    assertEquals(chatReviewSystemPrompt.includes(`"${step}"`), true, step);
  }
});

Deno.test("the instruction under exam says only what changes, and its format explains itself", () => {
  // Cada cambio cae en un solo lugar de la de siempre: si alguien la corrige, se nota aquí.
  for (const [before, after] of chatReviewNextEdits) {
    assertEquals(chatReviewSystemPrompt.split(before).length, 2, before);
    assertEquals(chatReviewNextSystemPrompt.includes(after), true, before);
  }
  const item = chatReviewNextOutputSchema.properties.acciones.items;
  assertEquals([...item.required].sort(), Object.keys(item.properties).sort());
  assertEquals(item.additionalProperties, false);
  for (const step of item.properties.paso.enum.filter((step) => step !== "no_aplica")) {
    assertEquals(chatReviewNextSystemPrompt.includes(`"${step}"`), true, step);
  }
  // Sin nada en examen, un chat de verdad y un caso del examen se leen con lo mismo.
  if (chatReviewNextEdits.length === 0) {
    assertEquals(chatReviewNextSystemPrompt, chatReviewSystemPrompt);
    assertEquals(chatReviewNextOutputSchema, chatReviewOutputSchema);
  }
});

Deno.test("the everyday review knows when the shop already ordered the part", () => {
  // Pasó su examen el 2026-12-31 (R-376): 25 nuevos y los 49 de siempre, todos bien.
  assertEquals(chatReviewSystemPrompt.includes(`"ya_se_pidio": una persona del taller`), true);
  const item = chatReviewOutputSchema.properties.acciones.items;
  assertEquals(item.properties.paso.enum.includes("ya_se_pidio"), true);
  assertEquals(item.required.includes("proveedor"), true);
});

Deno.test("what the shop already ordered is read by the database with the words the instruction teaches", async () => {
  const rules = await Deno.readTextFile(
    new URL(
      "../../migrations/20261231710000_what_the_chat_says_was_ordered.sql",
      import.meta.url,
    ),
  );
  assertEquals(rules.includes("= 'ya_se_pidio' then 'part_ordered'"), true);
  // Lo que la instrucción pide que llene es lo que la base lee.
  for (const field of ["lineas", "plazo", "plazo_acordado", "proveedor", "seguridad"]) {
    assertEquals(
      rules.includes(`p_action->>'${field}'`) || rules.includes(`p_action->'${field}'`),
      true,
      field,
    );
  }
  // Y nunca lo anota sola.
  assertEquals(/if p_auto then\s+return 'proposed';/.test(rules), true);
});

Deno.test("what the job card says about a part on its way is explained", async () => {
  const card = (await Promise.all([
    "20261218030000_the_part_each_job_waits_for",
    "20261218032000_the_customer_knows_when_the_part_arrives",
  ].map((name) => Deno.readTextFile(new URL(`../../migrations/${name}.sql`, import.meta.url)))))
    .join("\n");
  for (const key of ["estado", "llega", "a_mas_tardar", "se_le_dijo_a_mas_tardar"]) {
    assertEquals(card.includes(`'${key}'`), true, `the card sends ${key}`);
    assertEquals(chatReviewSystemPrompt.includes(`"${key}"`), true, `the prompt explains ${key}`);
  }
});

Deno.test("every lookup is a closed, strict, read-only question the prompt explains", () => {
  assertEquals(chatReviewTools.map((tool) => tool.name), [
    "ver_adjunto",
    "buscar_catalogo",
    "ver_trabajo",
    "ver_cliente",
    "ver_mensajes_anteriores",
  ]);
  for (const tool of chatReviewTools) {
    assertEquals(tool.strict, true);
    assertEquals(tool.input_schema.additionalProperties, false);
    assertEquals(
      [...tool.input_schema.required].sort(),
      Object.keys(tool.input_schema.properties).sort(),
    );
    assertEquals(chatReviewSystemPrompt.includes(`- ${tool.name}:`), true, tool.name);
  }
});

Deno.test("an unredeemable ticket asks nothing of Claude and finishes nothing", async () => {
  const { calls, rpc } = fakeRpc(null);
  let asked = false;
  const outcome = await runChatReview({
    rpc,
    createMessage: () => {
      asked = true;
      return Promise.resolve(answer("{}"));
    },
    model: "claude-opus-5-5",
    effort: "high",
  }, TICKET);
  assertEquals(outcome, { state: "ignored" });
  assertEquals(asked, false);
  assertEquals(calls.map((call) => call.fn), ["redeem_chat_review"]);
});

Deno.test("an instruction under exam reads only the cases that ask for it", async () => {
  const systemFor = async (extra: Record<string, unknown>) => {
    let params: Record<string, unknown> = {};
    await runChatReview({
      rpc: fakeRpc({ ...CONTEXT, ...extra }).rpc,
      createMessage: (sent) => {
        params = sent;
        return Promise.resolve(answer(DONE));
      },
      model: "claude-opus-5-5",
      effort: "high",
    }, TICKET);
    const sent = JSON.stringify(params.messages);
    assertEquals(sent.includes("instruccion"), false, "Claude never sees which one it runs with");
    return {
      system: (params.system as { text: string }[])[0].text,
      schema: (params.output_config as { format: { schema: unknown } }).format.schema,
    };
  };
  const current = { system: chatReviewSystemPrompt, schema: chatReviewOutputSchema };
  assertEquals(await systemFor({}), current);
  assertEquals(await systemFor({ instruccion: "otra" }), current);
  assertEquals(await systemFor({ instruccion: "siguiente" }), {
    system: chatReviewNextSystemPrompt,
    schema: chatReviewNextOutputSchema,
  });
});

Deno.test("what the instruction calls automatic is what the database may do alone", async () => {
  // Con «alta» se hacen solos el sí, la fecha y estos tres pasos; el resto espera su botón.
  assertEquals(chatReviewSystemPrompt.includes("El ERP no lo mueve solo"), false);
  assertEquals(
    chatReviewSystemPrompt.includes(`mueve solo "terminar", "empezar" y "entregado"`),
    true,
  );
  assertEquals(chatReviewSystemPrompt.includes("tareas incluidas, queda con su botón"), true);
  const rules = await Deno.readTextFile(
    new URL("../../migrations/20261231120000_claude_acts_type_by_type.sql", import.meta.url),
  );
  for (const step of ["finish", "start", "deliver"]) {
    assertEquals(rules.includes(`'${step}'`), true, step);
  }
});

Deno.test("a review asks for the structured answer and hands it to the database", async () => {
  const { calls, rpc } = fakeRpc(CONTEXT);
  let params: Record<string, unknown> = {};
  const visitas = [{ trabajo: "TR-0101", motivo: "retirar", desde: "2026-12-04 17:00" }];
  const result = {
    resumen: "Aprobó el presupuesto.",
    acciones: [{ tipo: "aprobacion_presupuesto" }],
  };
  const outcome = await runChatReview({
    rpc,
    createMessage: (sent) => {
      params = sent;
      return Promise.resolve(answer(JSON.stringify({ ...result, visitas })));
    },
    model: "claude-opus-5-5",
    effort: "high",
  }, TICKET);

  assertEquals(outcome, {
    state: "done",
    saved: 1,
    dropped: 0,
    applied: 1,
    alreadyDone: 0,
    visits: 1,
    calls: 1,
    lookups: 0,
  });
  assertEquals(params.model, "claude-opus-5-5");
  assertEquals(params.tool_choice, undefined);
  assertEquals(params.tools, chatReviewTools);
  assertEquals(params.output_config, {
    effort: "high",
    format: { type: "json_schema", schema: chatReviewOutputSchema },
  });
  // Las instrucciones quedan en caché una hora; el contexto, cinco minutos.
  assertEquals((params.system as Record<string, unknown>[])[0].cache_control, {
    type: "ephemeral",
    ttl: "1h",
  });
  const first = (params.messages as Record<string, unknown>[])[0].content as Record<
    string,
    unknown
  >[];
  assertEquals(first[0].cache_control, { type: "ephemeral" });
  const finish = calls.find((call) => call.fn === "finish_chat_review");
  assertEquals(finish?.args.p_review_id, REVIEW_ID);
  assertEquals(finish?.args.p_result, result);
  assertEquals(finish?.args.p_error_code, null);
  assertEquals(finish?.args.p_cost_usd, 0.0404);
  assertEquals(finish?.args.p_usage, { ...USAGE, llamadas: 1, consultas: {} });
  // Quién viene se guarda después de cerrar la revisión.
  assertEquals(calls.map((call) => call.fn), [
    "redeem_chat_review",
    "finish_chat_review",
    "save_chat_review_visits",
  ]);
  assertEquals(calls[2].args, { p_review_id: REVIEW_ID, p_visits: visitas });
});

Deno.test("a trial review answers with the model its ticket asks for", async () => {
  const { calls, rpc } = fakeRpc({ ...CONTEXT, modelo: "claude-opus-5-6" });
  let params: Record<string, unknown> = {};
  await runChatReview({
    rpc,
    createMessage: (sent) => {
      params = sent;
      return Promise.resolve(answer(JSON.stringify({ resumen: "", acciones: [], visitas: [] })));
    },
    model: "claude-opus-5-5",
    effort: "high",
  }, TICKET);
  assertEquals(params.model, "claude-opus-5-6");
  assertEquals(JSON.stringify(params.messages).includes("claude-opus"), false);
  const finish = calls.find((call) => call.fn === "finish_chat_review");
  assertEquals(finish?.args.p_model, "claude-opus-5-6");
});

Deno.test("a visit that cannot be saved never undoes the review", async () => {
  const { rpc } = fakeRpc(CONTEXT, { visitas: "se cae" });
  const outcome = await runChatReview({
    rpc,
    createMessage: () => Promise.resolve(answer(DONE)),
    model: "claude-opus-5-5",
    effort: "high",
  }, TICKET);
  assertEquals(outcome.state, "done");
  assertEquals(outcome.applied, 1);
  assertEquals(outcome.visits, undefined);
});

Deno.test("a failed review leaves the visits as they were", async () => {
  const { calls, rpc } = fakeRpc(CONTEXT);
  const outcome = await runChatReview({
    rpc,
    createMessage: () => Promise.reject({ status: 500, message: "" }),
    model: "claude-opus-5-5",
    effort: "high",
  }, TICKET);
  assertEquals(outcome.state, "failed");
  assertEquals(calls.some((call) => call.fn === "save_chat_review_visits"), false);
});

Deno.test("Claude looks things up in the ERP and answers with what it found", async () => {
  const job = { numero: "TR-0101", cobro: { saldo: 0 } };
  const catalog = { resultados: [{ nombre: "Caliper mecánico", sku: "C-1", precio: 10000 }] };
  const { calls, rpc } = fakeRpc(CONTEXT, { ver_trabajo: job, buscar_catalogo: catalog });
  const sent: Record<string, unknown>[] = [];
  const first = asks(["ver_trabajo", { numero: "TR-0101" }], ["buscar_catalogo", {
    texto: "caliper",
  }]);
  const outcome = await runChatReview({
    rpc,
    createMessage: (params) => {
      // La conversación crece vuelta a vuelta: se guarda como iba en cada una.
      sent.push({ ...params, messages: [...params.messages as unknown[]] });
      return Promise.resolve(sent.length === 1 ? first : answer(DONE));
    },
    model: "claude-opus-5-5",
    effort: "high",
  }, TICKET);

  assertEquals(outcome.state, "done");
  assertEquals(outcome.calls, 2);
  assertEquals(outcome.lookups, 2);
  const lookups = calls.filter((call) => call.fn === "chat_review_lookup");
  assertEquals(lookups.map((call) => call.args), [
    { p_review_id: REVIEW_ID, p_tool: "ver_trabajo", p_args: { numero: "TR-0101" } },
    { p_review_id: REVIEW_ID, p_tool: "buscar_catalogo", p_args: { texto: "caliper" } },
  ]);
  // La segunda vuelta lleva la respuesta entera (con su razonamiento) y un
  // resultado por consulta, en el mismo orden.
  const messages = sent[1].messages as Record<string, unknown>[];
  assertEquals(messages.length, 3);
  assertEquals((sent[0].messages as unknown[]).length, 1);
  assertEquals(messages[1], { role: "assistant", content: first.content });
  assertEquals(messages[2], {
    role: "user",
    content: [
      { type: "tool_result", tool_use_id: "toolu_1", content: JSON.stringify(job) },
      { type: "tool_result", tool_use_id: "toolu_2", content: JSON.stringify(catalog) },
    ],
  });
  // El uso y el costo son la suma de las dos llamadas.
  const finish = calls.find((call) => call.fn === "finish_chat_review");
  assertEquals(finish?.args.p_cost_usd, 0.0808);
  assertEquals(finish?.args.p_usage, {
    input_tokens: 10000,
    output_tokens: 2000,
    cache_read_input_tokens: 4000,
    cache_creation_input_tokens: 0,
    cache_creation_1h_input_tokens: 0,
    llamadas: 2,
    consultas: { ver_trabajo: 1, buscar_catalogo: 1 },
  });
});

Deno.test("an attachment of the chat is downloaded and shown, never from another bucket", async () => {
  const pointer = {
    bucket: "chat-attachments",
    path: "t/c/receipt.jpg",
    formato: "image/jpeg",
    bytes: 3,
    archivo: "imagen.jpg",
    de: "cliente",
    cuando: "2026-12-02 15:30",
  };
  const run = async (lookup: Record<string, unknown>, file: Uint8Array | null) => {
    const { rpc } = fakeRpc(CONTEXT, { ver_adjunto: lookup });
    const downloads: string[] = [];
    let second: Record<string, unknown> = {};
    let round = 0;
    await runChatReview({
      rpc,
      createMessage: (params) => {
        round += 1;
        if (round === 1) return Promise.resolve(asks(["ver_adjunto", { mensaje_id: MESSAGE_ID }]));
        second = { ...params, messages: [...params.messages as unknown[]] };
        return Promise.resolve(answer(DONE));
      },
      downloadAttachment: (bucket, path) => {
        downloads.push(`${bucket}/${path}`);
        return Promise.resolve(file);
      },
      model: "claude-opus-5-5",
      effort: "high",
    }, TICKET);
    const results = (second.messages as Record<string, unknown>[])[2].content as Record<
      string,
      unknown
    >[];
    return { downloads, result: results[0] };
  };

  const image = await run(pointer, new Uint8Array([1, 2, 3]));
  assertEquals(image.downloads, ["chat-attachments/t/c/receipt.jpg"]);
  const blocks = image.result.content as Record<string, unknown>[];
  assertEquals(blocks[1], {
    type: "image",
    source: { type: "base64", media_type: "image/jpeg", data: "AQID" },
  });
  assertEquals(String(blocks[0].text).includes("lo mandó el cliente"), true);

  const pdf = await run(
    { ...pointer, formato: "application/pdf", archivo: "presupuesto.pdf" },
    new Uint8Array([1, 2, 3]),
  );
  assertEquals((pdf.result.content as Record<string, unknown>[])[1], {
    type: "document",
    source: { type: "base64", media_type: "application/pdf", data: "AQID" },
  });

  // Un audio, un archivo enorme, otro bucket o una descarga vacía no se abren.
  const refused: [Record<string, unknown>, Uint8Array | null][] = [
    [{ ...pointer, formato: "audio/ogg" }, new Uint8Array([1])],
    [{ ...pointer, bytes: 9_000_000 }, new Uint8Array([1])],
    [{ ...pointer, bucket: "product-images" }, new Uint8Array([1])],
    [pointer, null],
    [{ error: "Ese mensaje no tiene un adjunto guardado." }, new Uint8Array([1])],
  ];
  for (const [lookup, file] of refused) {
    const outcome = await run(lookup, file);
    assertEquals(outcome.result.is_error, true);
    assertEquals(typeof outcome.result.content, "string");
  }
  assertEquals((await run({ ...pointer, bucket: "product-images" }, null)).downloads, []);
});

Deno.test("a lookup that fails or does not exist comes back as an error, and the review goes on", async () => {
  const { calls, rpc } = fakeRpc(CONTEXT);
  let second: Record<string, unknown> = {};
  let round = 0;
  const outcome = await runChatReview({
    rpc,
    createMessage: (params) => {
      round += 1;
      if (round === 1) {
        return Promise.resolve(asks(["ver_cliente", {}], ["borrar_trabajo", { numero: "1" }]));
      }
      second = { ...params, messages: [...params.messages as unknown[]] };
      return Promise.resolve(answer(DONE));
    },
    model: "claude-opus-5-5",
    effort: "high",
  }, TICKET);
  assertEquals(outcome.state, "done");
  // Lo que no es una consulta conocida nunca llega a la base.
  assertEquals(
    calls.filter((call) => call.fn === "chat_review_lookup").map((call) => call.args.p_tool),
    ["ver_cliente"],
  );
  assertEquals((second.messages as Record<string, unknown>[])[2].content, [
    {
      type: "tool_result",
      tool_use_id: "toolu_1",
      content: "No se pudo consultar el ERP.",
      is_error: true,
    },
    {
      type: "tool_result",
      tool_use_id: "toolu_2",
      content: "Esa consulta no existe.",
      is_error: true,
    },
  ]);
});

Deno.test("lookups stop after their rounds, and asking again after that fails the review", async () => {
  const { calls, rpc } = fakeRpc(CONTEXT, { ver_cliente: { nombre: "Camila" } });
  const sent: Record<string, unknown>[][] = [];
  const outcome = await runChatReview({
    rpc,
    createMessage: (params) => {
      sent.push([...params.messages as Record<string, unknown>[]]);
      return Promise.resolve(asks(["ver_cliente", {}]));
    },
    model: "claude-opus-5-5",
    effort: "high",
  }, TICKET);
  assertEquals(outcome.state, "failed");
  assertEquals(outcome.code, "demasiadas_consultas");
  assertEquals(outcome.calls, CHAT_REVIEW_LOOKUP_ROUNDS + 2);
  assertEquals(
    calls.filter((call) => call.fn === "chat_review_lookup").length,
    CHAT_REVIEW_LOOKUP_ROUNDS,
  );
  // La vuelta que ya no puede consultar recibe el aviso de responder.
  const last = sent[sent.length - 1];
  assertEquals(last[last.length - 1].content, [{
    type: "tool_result",
    tool_use_id: "toolu_1",
    content: "No quedan consultas en esta revisión: responde ahora con lo que tienes.",
    is_error: true,
  }]);
  assertEquals(
    calls.find((call) => call.fn === "finish_chat_review")?.args.p_error_code,
    "demasiadas_consultas",
  );
});

Deno.test("past its time budget a review stops looking things up", async () => {
  const { calls, rpc } = fakeRpc(CONTEXT, { ver_cliente: { nombre: "Camila" } });
  let clock = 0;
  let round = 0;
  const outcome = await runChatReview({
    rpc,
    createMessage: () => {
      round += 1;
      clock += 200_000;
      return Promise.resolve(round === 1 ? asks(["ver_cliente", {}]) : answer(DONE));
    },
    model: "claude-opus-5-5",
    effort: "high",
    now: () => clock,
  }, TICKET);
  assertEquals(outcome.state, "done");
  assertEquals(calls.filter((call) => call.fn === "chat_review_lookup").length, 0);
});

Deno.test("no balance is filed as a failed review, not swallowed", async () => {
  const { calls, rpc } = fakeRpc(CONTEXT);
  const outcome = await runChatReview({
    rpc,
    createMessage: () =>
      Promise.reject({ status: 400, message: "Your credit balance is too low to access the API" }),
    model: "claude-opus-5-5",
    effort: "high",
  }, TICKET);
  assertEquals(outcome, { state: "failed", code: "sin_saldo", calls: 0, lookups: 0 });
  const finish = calls.find((call) => call.fn === "finish_chat_review");
  assertEquals(finish?.args.p_error_code, "sin_saldo");
  assertEquals(finish?.args.p_result, {});
});

Deno.test("a missing key, a refusal, a cut answer and bad JSON each fail with their code", async () => {
  const cut: ChatReviewMessage = {
    stop_reason: "max_tokens",
    content: [{ type: "tool_use", id: "toolu_1", name: "ver_cliente", input: {} }],
    usage: USAGE,
  };
  const cases: [ChatReviewMessage | null, string][] = [
    [null, "sin_configuracion"],
    [answer("", "refusal"), "rechazo"],
    [answer('{"resumen":"a"', "max_tokens"), "respuesta_cortada"],
    // Una consulta cortada a medias no se corre.
    [cut, "respuesta_cortada"],
    [answer("no es json"), "respuesta_invalida"],
  ];
  for (const [message, code] of cases) {
    const { calls, rpc } = fakeRpc(CONTEXT, { ver_cliente: {} });
    const outcome = await runChatReview({
      rpc,
      createMessage: message ? () => Promise.resolve(message) : null,
      model: "claude-opus-5-5",
      effort: "high",
    }, TICKET);
    assertEquals(outcome.code, code);
    assertEquals(calls.filter((call) => call.fn === "chat_review_lookup").length, 0);
    assertEquals(
      calls.find((call) => call.fn === "finish_chat_review")?.args.p_error_code,
      code,
    );
  }
});
