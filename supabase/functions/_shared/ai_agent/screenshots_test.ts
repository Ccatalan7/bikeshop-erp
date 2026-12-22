// Pantallazos en el asistente (20261213010000): el runtime los adjunta, los
// lee del hilo y el modelo los recibe con su número; el proveedor de Claude
// los manda como bloques de imagen.
import type {
  AgentAuthority,
  AgentGatewayRequest,
  AgentImageInput,
  AgentProviderRequest,
  AgentProviderTurn,
} from "./contracts.ts";
import { createDefaultAgentToolRegistry } from "./tool_registry.ts";
import { AgentProviderRouter } from "./providers/provider.ts";
import { createAnthropicMessagesProvider } from "./providers/anthropic.ts";
import type { AgentRunLease, AgentRunStore, StoredThreadImage } from "./run_store.ts";
import { executeAgentRun } from "./runtime.ts";
import type { AgentToolExecutor } from "./tool_executor.ts";
import { AgentPricingCatalog } from "./pricing.ts";

const userId = "11111111-1111-4111-8111-111111111111";
const tenantId = "22222222-2222-4222-8222-222222222222";
const threadId = "33333333-3333-4333-8333-333333333333";
const runId = "44444444-4444-4444-8444-444444444444";
const requestId = "55555555-5555-4555-8555-555555555555";
const leaseToken = "66666666-6666-4666-8666-666666666666";
const firstMessageId = "77777777-7777-4777-8777-777777777771";
const currentMessageId = "77777777-7777-4777-8777-777777777772";
const authorityFingerprint = "a".repeat(64);
const pricingCatalog = AgentPricingCatalog.parse(JSON.stringify({
  "gpt-test-exact": {
    inputMicrousdPerMillionTokens: 1_000_000,
    outputMicrousdPerMillionTokens: 2_000_000,
  },
}));
const authority: AgentAuthority = {
  userId,
  tenantId,
  role: "admin",
  permissions: {},
  capabilities: ["ai.read.operational"],
  authorityFingerprint,
};

function assert(condition: unknown, message: string): asserts condition {
  if (!condition) throw new Error(message);
}

function assertEquals(actual: unknown, expected: unknown, message: string): void {
  const actualJson = JSON.stringify(actual);
  const expectedJson = JSON.stringify(expected);
  if (actualJson !== expectedJson) {
    throw new Error(`${message}: expected ${expectedJson}, received ${actualJson}`);
  }
}

function image(data: string, sha: string, mediaType: AgentImageInput["mediaType"] = "image/jpeg") {
  return { mediaType, data, width: 1568, height: 882, sha256: sha.repeat(64) };
}

function request(images?: readonly AgentImageInput[]): AgentGatewayRequest {
  return {
    version: 1,
    clientRequestId: requestId,
    threadId: images ? threadId : null,
    modelRole: "fast",
    message: "estaba tratando de crear el juego y no me deja",
    viewContext: { kind: "none", jobIds: [], truncated: false },
    ...(images ? { images } : {}),
  };
}

function stored(messageId: string, ordinal: number, data: string): StoredThreadImage {
  return {
    messageId,
    ordinal,
    mediaType: "image/jpeg",
    width: 1568,
    height: 882,
    sha256: "c".repeat(64),
    data,
  };
}

class ScreenshotRunStore implements AgentRunStore {
  attached: Array<readonly AgentImageInput[]> = [];
  threadReads = 0;
  requestHashes: string[] = [];

  constructor(
    readonly leaseValue: AgentRunLease,
    readonly storedImages: readonly StoredThreadImage[],
  ) {}

  begin(input: Parameters<AgentRunStore["begin"]>[0]) {
    this.requestHashes.push(input.requestHash);
    return Promise.resolve(this.leaseValue);
  }
  attachImages(input: { lease: AgentRunLease; images: readonly AgentImageInput[] }) {
    this.attached.push(input.images);
    return Promise.resolve();
  }
  threadImages() {
    this.threadReads++;
    return Promise.resolve(this.storedImages);
  }
  heartbeat() {
    return Promise.resolve({ cancelRequested: false });
  }
  recordProviderAttempt() {
    return Promise.resolve();
  }
  recordToolReceipt() {
    return Promise.resolve();
  }
  complete(input: Parameters<AgentRunStore["complete"]>[0]) {
    return Promise.resolve({
      threadId,
      runId,
      runStatus: "succeeded" as const,
      terminalErrorCode: null,
      response: { content: input.content!, cards: input.cards ?? [] },
    });
  }
}

function lease(canonicalMessages: AgentRunLease["canonicalMessages"]): AgentRunLease {
  return {
    authorityTenantId: tenantId,
    actorUserId: userId,
    authorityFingerprint,
    threadId,
    runId,
    runStatus: "running",
    runDisposition: "claimed",
    terminalErrorCode: null,
    replayed: false,
    leaseToken,
    fenceToken: 1,
    canonicalSummary: null,
    canonicalMessages,
    terminalResponse: null,
    nextProviderAttemptNo: 1,
    nextToolOrdinal: 1,
  };
}

const noTools: AgentToolExecutor = {
  execute() {
    return Promise.reject(new Error("unexpected tool"));
  },
  workshopViewContext() {
    return Promise.reject(new Error("unexpected view context"));
  },
};

function router(capture: AgentProviderRequest[]) {
  return new AgentProviderRouter({
    providers: [{
      id: "openai",
      modelFor: () => "gpt-test-exact",
      generate(providerRequest: AgentProviderRequest): Promise<AgentProviderTurn> {
        capture.push(providerRequest);
        return Promise.resolve({
          text: "Ya quedó.",
          toolCalls: [],
          usage: { inputTokens: 2, outputTokens: 1, totalTokens: 3 },
          finishReason: "stop",
        });
      },
    }],
    routes: {
      fast: { provider: "openai" },
      deep: { provider: "openai" },
      vision: { provider: "openai" },
      light: { provider: "openai" },
      frontier: { provider: "openai" },
    },
  });
}

async function run(store: ScreenshotRunStore, gatewayRequest: AgentGatewayRequest) {
  const captured: AgentProviderRequest[] = [];
  await executeAgentRun(gatewayRequest, authority, {
    providerRouter: router(captured),
    toolRegistry: createDefaultAgentToolRegistry(),
    toolExecutor: noTools,
    runStore: store,
    auditHmacKey: "unit-test-hmac-key-".repeat(2),
    pricingCatalog,
  }, new AbortController().signal);
  return captured;
}

Deno.test("un turno con pantallazos los adjunta y el modelo los lee con su número", async () => {
  const store = new ScreenshotRunStore(
    lease([{ role: "user", content: "estaba tratando de crear el juego y no me deja", messageId: currentMessageId, imageCount: 0 }]),
    [stored(currentMessageId, 1, "UE5HMQ=="), stored(currentMessageId, 2, "UE5HMg==")],
  );
  const images = [image("UE5HMQ==", "1"), image("UE5HMg==", "2")];
  const captured = await run(store, request(images));

  assertEquals(store.attached.length, 1, "las imágenes se adjuntan una vez");
  assertEquals(store.attached[0].map((item) => item.sha256[0]), ["1", "2"], "en su orden");
  assertEquals(store.threadReads, 1, "se leen del hilo una vez");
  const last = captured[0].messages.at(-1)!;
  assert(last.role === "user", "el turno termina en el mensaje de la persona");
  assertEquals(
    last.images?.map((item) => [item.label, item.data]),
    [["Pantallazo 1", "UE5HMQ=="], ["Pantallazo 2", "UE5HMg=="]],
    "el modelo recibe cada pantallazo con su número",
  );
  assert(
    captured[0].systemInstruction.includes("PANTALLAZOS:"),
    "la instrucción dice cómo leerlos y cómo cerrar con «Revisado»",
  );
});

Deno.test("los pantallazos de mensajes anteriores conservan su número", async () => {
  const store = new ScreenshotRunStore(
    lease([
      { role: "user", content: "mira esto", messageId: firstMessageId, imageCount: 2 },
      { role: "assistant", content: "¿Qué esperabas ver?" },
      { role: "user", content: "y esto también", messageId: currentMessageId, imageCount: 0 },
    ]),
    [
      stored(firstMessageId, 1, "QQ=="),
      stored(firstMessageId, 2, "Qg=="),
      stored(currentMessageId, 1, "Qw=="),
    ],
  );
  const captured = await run(store, request([image("Qw==", "3")]));
  const users = captured[0].messages.filter((message) => message.role === "user" && message.images);
  assertEquals(
    users.map((message) => message.role === "user" ? message.images?.map((item) => item.label) : []),
    [["Pantallazo 1", "Pantallazo 2"], ["Pantallazo 3"]],
    "la numeración sigue el orden del hilo, como en el reporte",
  );
});

Deno.test("un pantallazo que ya no viaja se sigue nombrando por su número", async () => {
  const store = new ScreenshotRunStore(
    lease([
      { role: "user", content: "mira esto", messageId: firstMessageId, imageCount: 1 },
      { role: "assistant", content: "Lo veo." },
      { role: "user", content: "¿y ahora?", messageId: currentMessageId, imageCount: 0 },
    ]),
    [],
  );
  const captured = await run(store, { ...request(), threadId });
  const first = captured[0].messages.find((message) =>
    message.role === "user" && message.text.startsWith("mira esto")
  )!;
  assert(first.role === "user", "el mensaje sigue en el historial");
  assertEquals(first.images, undefined, "sin bytes no hay bloque de imagen");
  assert(
    first.text.includes("(Pantallazo 1: ya no se adjunta)"),
    "el modelo sabe que existió el pantallazo 1",
  );
  assertEquals(store.threadReads, 1, "el historial con imágenes las pide aunque el turno no traiga");
});

Deno.test("un turno sin imágenes no hace ningún viaje más ni cambia la instrucción", async () => {
  const store = new ScreenshotRunStore(
    lease([{ role: "user", content: "Organiza el día", messageId: currentMessageId, imageCount: 0 }]),
    [],
  );
  const captured = await run(store, request());
  assertEquals(store.attached.length, 0, "nada que adjuntar");
  assertEquals(store.threadReads, 0, "nada que leer");
  assert(
    !captured[0].systemInstruction.includes("PANTALLAZOS:"),
    "la instrucción de siempre",
  );
});

Deno.test("el hash del turno cambia con las imágenes pero no con su base64", async () => {
  const canonical = [{ role: "user" as const, content: "x", messageId: currentMessageId, imageCount: 0 }];
  const sameA = new ScreenshotRunStore(lease(canonical), [stored(currentMessageId, 1, "QQ==")]);
  const sameB = new ScreenshotRunStore(lease(canonical), [stored(currentMessageId, 1, "QQ==")]);
  const other = new ScreenshotRunStore(lease(canonical), [stored(currentMessageId, 1, "QQ==")]);
  await run(sameA, request([image("QQ==", "1")]));
  await run(sameB, request([{ ...image("QUFB", "1") }]));
  await run(other, request([image("QQ==", "9")]));
  assertEquals(sameA.requestHashes[0], sameB.requestHashes[0], "el hash mira el sha256, no los bytes en texto");
  assert(sameA.requestHashes[0] !== other.requestHashes[0], "otras imágenes son otro pedido");
});

Deno.test("Claude recibe cada pantallazo como bloque de imagen, con su número antes", async () => {
  let payload: Record<string, unknown> | undefined;
  const provider = createAnthropicMessagesProvider({
    modelByRole: {
      fast: "claude-sonnet-5",
      deep: "claude-opus-5",
      vision: "claude-sonnet-5",
      light: "claude-haiku-5-5",
      frontier: "claude-fable-5-2",
    },
    apiKey: "anthropic-test-key",
    fetchImpl: (_input, init) => {
      payload = JSON.parse(init?.body as string);
      return Promise.resolve(new Response(JSON.stringify({
        id: "msg_test",
        type: "message",
        role: "assistant",
        model: "claude-sonnet-5",
        content: [{ type: "text", text: "Lo veo." }],
        stop_reason: "end_turn",
        stop_sequence: null,
        usage: { input_tokens: 10, output_tokens: 4 },
      }), { status: 200 }));
    },
  });
  await provider.generate({
    modelRole: "fast",
    systemInstruction: "Política",
    messages: [
      {
        role: "user",
        text: "mira",
        images: [
          { label: "Pantallazo 1", mediaType: "image/png", data: "UE5H" },
          { label: "Pantallazo 2", mediaType: "image/jpeg", data: "SlBH" },
        ],
      },
    ],
    tools: [],
    maxOutputTokens: 512,
  }, new AbortController().signal);
  const messages = payload?.messages as Array<{ content: Array<Record<string, unknown>> }>;
  assertEquals(
    messages[0].content.map((block) => block.type),
    ["text", "image", "text", "image", "text"],
    "número, imagen, número, imagen y el texto de la persona",
  );
  assertEquals(messages[0].content[0], { type: "text", text: "Pantallazo 1" }, "el número va antes");
  assertEquals(
    messages[0].content[1],
    { type: "image", source: { type: "base64", media_type: "image/png", data: "UE5H" } },
    "la primera imagen va sin marca de caché",
  );
  assertEquals(
    messages[0].content[3].cache_control,
    { type: "ephemeral" },
    "la última imagen marca el caché para el turno siguiente",
  );
});
