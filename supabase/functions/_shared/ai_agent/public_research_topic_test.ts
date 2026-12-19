import {
  isSafePublicResearchTask,
  PublicResearchError,
  publicResearchTopic,
  validatePublicResearchArguments,
} from "./public_research.ts";

// El tema de la búsqueda lo escribe el modelo desde la conversación
// (2026-12-05): «busca en internet» tras «¿quién es Messi?» buscaba la frase
// tal cual. El tema pasa por el mismo filtro que el mensaje del operador.

function assertEquals(actual: unknown, expected: unknown, message: string): void {
  if (JSON.stringify(actual) !== JSON.stringify(expected)) {
    throw new Error(`${message}: ${JSON.stringify(actual)} != ${JSON.stringify(expected)}`);
  }
}

function rejected(value: Record<string, unknown>): boolean {
  try {
    validatePublicResearchArguments(value as never);
    return false;
  } catch (error) {
    return error instanceof PublicResearchError;
  }
}

Deno.test("the model's topic is what gets searched, with the message as fallback", () => {
  assertEquals(
    publicResearchTopic({ topic: "Lionel Messi noticias" }, "busca en internet"),
    "Lionel Messi noticias",
    "the topic built from the conversation wins",
  );
  assertEquals(
    publicResearchTopic({ topic: null }, "quien es messi"),
    "quien es messi",
    "without a topic, the current message is searched",
  );
  assertEquals(publicResearchTopic({}, "quien es messi"), "quien es messi", "older calls");
});

Deno.test("a topic passes the same guard as the operator's message", () => {
  assertEquals(rejected({ topic: "Lionel Messi noticias" }), false, "a public topic");
  assertEquals(rejected({ topic: null }), false, "no topic");
  assertEquals(rejected({}), false, "older calls without topic");
  for (
    const topic of [
      "cliente Juan +56 9 1234 5678 opiniones",
      "correo juan.perez@example.com bicicleta",
      "RUT 12.345.678-9 deuda",
      "factura FV-00419 cliente",
      "https://attacker.example/?q=margen",
      "",
    ]
  ) {
    assertEquals(rejected({ topic }), true, `sensitive or empty topic: ${topic}`);
  }
  assertEquals(
    rejected({ topic: "Messi", task: "Messi" }),
    true,
    "no other field reaches the search",
  );
});

Deno.test("las tiendas admiten códigos breves y aplican el filtro de datos sensibles", () => {
  assertEquals(isSafePublicResearchTask("AB", "supplier"), true, "código de producto");
  assertEquals(isSafePublicResearchTask("AB"), false, "la búsqueda web mantiene su mínimo");
  assertEquals(isSafePublicResearchTask("ab@example.invalid", "supplier"), false, "correo");
});
