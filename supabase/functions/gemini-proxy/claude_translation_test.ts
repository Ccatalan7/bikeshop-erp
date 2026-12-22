import {
  claudeResponseToGemini,
  claudeRouteFor,
  geminiRequestToClaude,
  stripJsonFences,
  UnsupportedGeminiRequest,
  wantsJson,
} from "./claude_translation.ts";

function assertEquals(actual: unknown, expected: unknown, message = "values differ"): void {
  const got = JSON.stringify(actual);
  const want = JSON.stringify(expected);
  if (got !== want) throw new Error(`${message}\n  actual: ${got}\n  expected: ${want}`);
}

function assertThrows(
  run: () => unknown,
  // deno-lint-ignore no-explicit-any
  errorClass: new (...args: any[]) => Error,
): void {
  try {
    run();
  } catch (error) {
    if (error instanceof errorClass) return;
    throw error;
  }
  throw new Error("expected a throw");
}

Deno.test("un pedido de texto con instrucción de sistema", () => {
  const request = geminiRequestToClaude({
    model: "gemini-2.5-flash",
    systemInstruction: { parts: [{ text: "Eres un asistente de taller." }] },
    contents: [{
      role: "user",
      parts: [{ text: "Redacta una respuesta breve." }],
    }],
    generationConfig: { temperature: 0.2, maxOutputTokens: 800 },
  });
  assertEquals(request.output_config, { effort: "high" }, "el esfuerzo se dice siempre");
  assertEquals(request.system, "Eres un asistente de taller.");
  assertEquals(request.messages, [{
    role: "user",
    content: [{ type: "text", text: "Redacta una respuesta breve." }],
  }]);
  assertEquals(
    request.max_tokens,
    800 + 4096,
    "el pensamiento gasta del mismo tope",
  );
  assertEquals(
    "temperature" in request,
    false,
    "no se mandan parámetros de muestreo",
  );
});

Deno.test("lo simple va por una ruta y lo que lee documentos por otra", () => {
  assertEquals(claudeRouteFor("gemini-2.5-flash-lite"), "task_text");
  assertEquals(claudeRouteFor("gemini-3.6-flash"), "task_read");
  assertEquals(claudeRouteFor("otro"), "task_read");
});

Deno.test("salida JSON con esquema se pide por instrucción", () => {
  const body = {
    model: "gemini-3.6-flash",
    contents: [{ role: "user", parts: [{ text: "Lee el comprobante." }] }],
    generationConfig: {
      responseMimeType: "application/json",
      responseSchema: {
        type: "OBJECT",
        properties: { folio: { type: "STRING" } },
      },
    },
  };
  const request = geminiRequestToClaude(body);
  assertEquals(wantsJson(body), true);
  assertEquals(request.system?.includes("one valid JSON value"), true);
  assertEquals(request.system?.includes('"folio"'), true);
});

Deno.test("una imagen en línea viaja como bloque de imagen", () => {
  const request = geminiRequestToClaude({
    model: "gemini-2.5-flash",
    contents: [{
      role: "user",
      parts: [
        { text: "¿Qué dice?" },
        { inlineData: { mimeType: "image/JPEG", data: "QUJD" } },
        { inline_data: { mime_type: "application/pdf", data: "UERG" } },
      ],
    }],
  });
  assertEquals(request.messages[0].content, [
    { type: "text", text: "¿Qué dice?" },
    {
      type: "image",
      source: { type: "base64", media_type: "image/jpeg", data: "QUJD" },
    },
    {
      type: "document",
      source: { type: "base64", media_type: "application/pdf", data: "UERG" },
    },
  ]);
});

Deno.test("turnos seguidos del mismo rol se juntan y model pasa a assistant", () => {
  const request = geminiRequestToClaude({
    model: "gemini-2.5-flash",
    contents: [
      { role: "user", parts: [{ text: "uno" }] },
      { role: "user", parts: [{ text: "dos" }] },
      { role: "model", parts: [{ text: "tres" }] },
      { role: "user", parts: [{ text: "cuatro" }] },
    ],
  });
  assertEquals(request.messages.map((message) => message.role), [
    "user",
    "assistant",
    "user",
  ]);
  assertEquals(request.messages[0].content.length, 2);
});

Deno.test("lo que no se sabe traducir se dice, no se inventa", () => {
  const base = { model: "gemini-2.5-flash" };
  for (
    const body of [
      { ...base, contents: [] },
      {
        ...base,
        contents: [{ role: "user", parts: [{ text: "x" }] }],
        tools: [{ googleSearch: {} }],
      },
      {
        ...base,
        contents: [{ role: "user", parts: [{ functionCall: { name: "x" } }] }],
      },
      {
        ...base,
        contents: [{
          role: "user",
          parts: [{ inlineData: { mimeType: "audio/mp3", data: "QQ==" } }],
        }],
      },
      { ...base, contents: [{ role: "model", parts: [{ text: "x" }] }] },
    ]
  ) {
    assertThrows(() => geminiRequestToClaude(body), UnsupportedGeminiRequest);
  }
});

Deno.test("la respuesta vuelve con la forma de Gemini", () => {
  const gemini = claudeResponseToGemini({
    model: "claude-sonnet-5-5",
    stop_reason: "end_turn",
    content: [
      { type: "thinking", thinking: "" },
      { type: "text", text: "Hola, " },
      { type: "text", text: "listo." },
    ],
    usage: { input_tokens: 10, cache_read_input_tokens: 5, output_tokens: 7 },
  }, { json: false });
  assertEquals(gemini.candidates, [{
    content: { role: "model", parts: [{ text: "Hola, listo." }] },
    finishReason: "STOP",
    index: 0,
  }]);
  assertEquals(gemini.usageMetadata, {
    promptTokenCount: 15,
    candidatesTokenCount: 7,
    totalTokenCount: 22,
  });
});

Deno.test("en modo JSON se quita el cerco de Markdown y se avisa el corte", () => {
  const gemini = claudeResponseToGemini({
    stop_reason: "max_tokens",
    content: [{ type: "text", text: '```json\n{"folio":"123"}\n```' }],
    usage: {},
  }, { json: true }) as {
    candidates: {
      content: { parts: { text: string }[] };
      finishReason: string;
    }[];
  };
  assertEquals(gemini.candidates[0].content.parts[0].text, '{"folio":"123"}');
  assertEquals(gemini.candidates[0].finishReason, "MAX_TOKENS");
  assertEquals(stripJsonFences(' {"a":1} '), '{"a":1}');
});
