/// Lo que cuesta cada llamada a Claude, al centavo: el único dueño de los
/// precios en el ERP. Lo usan el asistente (`ai_agent/pricing.ts`), Claude en
/// los chats (`chat_review.ts`) y el traductor de `gemini-proxy`.
///
/// Precios oficiales por millón de tokens, leídos el 2026-12-04 en
/// https://platform.claude.com/docs/en/about-claude/pricing. Cada llamada
/// paga cuatro tarifas distintas: la entrada nueva, lo escrito al caché (1,25×
/// la entrada si dura 5 minutos, 2× si dura una hora), lo leído del caché
/// (1/20 de la entrada en Opus y Sonnet 5.5 y 5.6, 1/10 en los demás) y la
/// salida. Cobrar todo como entrada nueva —lo que hacía el asistente hasta ese
/// día— inflaba su gasto cerca del doble.
///
/// Haiku 5.5 cobra más cuando el prompt de UNA llamada (entrada, caché leído y
/// escrito) pasa de 100.000 tokens: por eso el costo se calcula llamada por
/// llamada y después se suma, nunca sobre usos ya sumados.
///
/// Un modelo que salió después de escribir esta lista llega con su precio desde
/// la base ([registerClaudePrices]): lo leyó en esa misma página el vigilante
/// de modelos. Lo que está escrito aquí manda.

export interface ClaudeModelPrice {
  /// Microdólares por millón de tokens (US$4 = 4.000.000).
  input: number;
  cacheWrite5m: number;
  cacheWrite1h: number;
  cacheRead: number;
  output: number;
}

interface ClaudePriceTiers {
  base: ClaudeModelPrice;
  /// Desde cuántos tokens de prompt por llamada rige `price`.
  longPrompt?: { aboveTokens: number; price: ClaudeModelPrice };
}

const usd = (value: number) => Math.round(value * 1_000_000);

function price(
  input: number,
  cacheWrite5m: number,
  cacheWrite1h: number,
  cacheRead: number,
  output: number,
): ClaudeModelPrice {
  return Object.freeze({
    input: usd(input),
    cacheWrite5m: usd(cacheWrite5m),
    cacheWrite1h: usd(cacheWrite1h),
    cacheRead: usd(cacheRead),
    output: usd(output),
  });
}

const CLAUDE_PRICES: Readonly<Record<string, ClaudePriceTiers>> = Object.freeze({
  "claude-fable-5-2": { base: price(8, 10, 16, 0.2, 40) },
  "claude-opus-5-6": { base: price(4, 5, 8, 0.2, 20) },
  "claude-opus-5-5": { base: price(4, 5, 8, 0.2, 20) },
  "claude-opus-5": { base: price(5, 6.25, 10, 0.5, 25) },
  "claude-sonnet-5-6": { base: price(2, 2.5, 4, 0.1, 10) },
  "claude-sonnet-5-5": { base: price(2, 2.5, 4, 0.1, 10) },
  "claude-sonnet-5": { base: price(2, 2.5, 4, 0.2, 10) },
  "claude-haiku-5-5": {
    base: price(0.1, 0.125, 0.2, 0.01, 0.5),
    longPrompt: { aboveTokens: 100_000, price: price(0.5, 0.625, 1, 0.05, 2.5) },
  },
});

/// Los que llegaron desde la base, por modelo.
const learnedPrices = new Map<string, ClaudePriceTiers>();

/// Un precio como viaja en JSON: las cinco tarifas y, si la hay, la de los
/// pedidos largos.
export interface ClaudePriceJson extends ClaudeModelPrice {
  longPrompt?: { aboveTokens: number; price: ClaudeModelPrice };
}

/// El precio escrito en este archivo, para guardarlo junto a los que lee el
/// vigilante. Null si el modelo no está en la lista.
export function knownClaudePrice(model: string): ClaudePriceJson | null {
  if (!Object.hasOwn(CLAUDE_PRICES, model)) return null;
  const { base, longPrompt } = CLAUDE_PRICES[model];
  return longPrompt ? { ...base, longPrompt } : { ...base };
}

/// Anota los precios que guardó el vigilante. Uno mal escrito se ignora: ese
/// modelo queda sin precio, que es lo que era.
export function registerClaudePrices(prices: unknown): void {
  if (!isRecord(prices)) return;
  for (const [model, raw] of Object.entries(prices)) {
    if (Object.hasOwn(CLAUDE_PRICES, model) || !isRecord(raw)) continue;
    const base = ratesOf(raw);
    const long = isRecord(raw.longPrompt) ? raw.longPrompt : null;
    const longRates = long && isRecord(long.price) ? ratesOf(long.price) : null;
    if (!base || (long && (!longRates || !isRate(long.aboveTokens)))) continue;
    learnedPrices.set(model, {
      base,
      ...(long && longRates
        ? { longPrompt: { aboveTokens: long.aboveTokens as number, price: longRates } }
        : {}),
    });
  }
}

function ratesOf(raw: Record<string, unknown>): ClaudeModelPrice | null {
  const { input, cacheWrite5m, cacheWrite1h, cacheRead, output } = raw;
  return isRate(input) && isRate(cacheWrite5m) && isRate(cacheWrite1h) && isRate(cacheRead) &&
      isRate(output)
    ? Object.freeze({ input, cacheWrite5m, cacheWrite1h, cacheRead, output })
    : null;
}

function isRate(value: unknown): value is number {
  return Number.isSafeInteger(value) && (value as number) > 0 && (value as number) <= 1_000_000_000;
}

function tiersOf(model: string): ClaudePriceTiers | undefined {
  return Object.hasOwn(CLAUDE_PRICES, model) ? CLAUDE_PRICES[model] : learnedPrices.get(model);
}

/// Los tokens de UNA llamada, por tarifa. `inputTokens` es sólo la entrada
/// nueva: lo que la API llama `input_tokens`, sin el caché.
export interface ClaudeTokenUsage {
  inputTokens: number;
  cacheReadTokens: number;
  cacheWrite5mTokens: number;
  cacheWrite1hTokens: number;
  outputTokens: number;
}

export function isPricedClaudeModel(model: string): boolean {
  return tiersOf(model) !== undefined;
}

/// El precio que rige para una llamada de ese tamaño, o null si el modelo no
/// está en la lista (un modelo nuevo no se cobra inventando su precio).
export function claudePriceFor(model: string, promptTokens = 0): ClaudeModelPrice | null {
  const tiers = tiersOf(model);
  if (!tiers) return null;
  return tiers.longPrompt && promptTokens > tiers.longPrompt.aboveTokens
    ? tiers.longPrompt.price
    : tiers.base;
}

/// Lee el `usage` de una respuesta de la API de mensajes. Lo escrito al
/// caché por una hora viene en `cache_creation.ephemeral_1h_input_tokens`;
/// el resto de `cache_creation_input_tokens` es de 5 minutos.
export function claudeTokenUsage(raw: unknown): ClaudeTokenUsage {
  const record = isRecord(raw) ? raw : {};
  const creation = isRecord(record.cache_creation) ? record.cache_creation : {};
  const written = count(record.cache_creation_input_tokens);
  const written1h = Math.min(
    written,
    count(record.cache_creation_1h_input_tokens ?? creation.ephemeral_1h_input_tokens),
  );
  return {
    inputTokens: count(record.input_tokens),
    cacheReadTokens: count(record.cache_read_input_tokens),
    cacheWrite5mTokens: written - written1h,
    cacheWrite1hTokens: written1h,
    outputTokens: count(record.output_tokens),
  };
}

export function claudePromptTokens(usage: ClaudeTokenUsage): number {
  return usage.inputTokens + usage.cacheReadTokens + usage.cacheWrite5mTokens +
    usage.cacheWrite1hTokens;
}

/// Microdólares de UNA llamada, redondeados hacia arriba al microdólar; null
/// si el modelo no tiene precio en la lista.
export function claudeCostMicrousd(model: string, usage: ClaudeTokenUsage): number | null {
  const rate = claudePriceFor(model, claudePromptTokens(usage));
  if (!rate) return null;
  const numerator = BigInt(validTokens(usage.inputTokens)) * BigInt(rate.input) +
    BigInt(validTokens(usage.cacheReadTokens)) * BigInt(rate.cacheRead) +
    BigInt(validTokens(usage.cacheWrite5mTokens)) * BigInt(rate.cacheWrite5m) +
    BigInt(validTokens(usage.cacheWrite1hTokens)) * BigInt(rate.cacheWrite1h) +
    BigInt(validTokens(usage.outputTokens)) * BigInt(rate.output);
  const microusd = (numerator + 999_999n) / 1_000_000n;
  if (microusd > BigInt(Number.MAX_SAFE_INTEGER)) {
    throw new Error("Claude call cost is out of range");
  }
  return Number(microusd);
}

function count(value: unknown): number {
  return typeof value === "number" && Number.isFinite(value) && value >= 0 ? Math.round(value) : 0;
}

function validTokens(value: number): number {
  if (!Number.isSafeInteger(value) || value < 0 || value > 100_000_000) {
    throw new Error("Claude usage is invalid");
  }
  return value;
}

function isRecord(value: unknown): value is Record<string, unknown> {
  return Boolean(value) && typeof value === "object" && !Array.isArray(value);
}
