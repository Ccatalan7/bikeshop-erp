// Pantallazos en el asistente (20261213010000): qué acepta el gateway.
import { digestGatewayImages, imageSize, parseGatewayRequest } from "./index.ts";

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

function assertRejects(operation: () => unknown, message: string): void {
  try {
    operation();
  } catch (_) {
    return;
  }
  throw new Error(`${message}: unexpectedly accepted`);
}

function base64(bytes: Uint8Array): string {
  let binary = "";
  for (const byte of bytes) binary += String.fromCharCode(byte);
  return btoa(binary);
}

/// Firma, un IHDR con su ancho y alto, y relleno: el gateway lee la cabecera,
/// no los píxeles.
function png(width: number, height: number): Uint8Array<ArrayBuffer> {
  const bytes = new Uint8Array(96);
  bytes.set([0x89, 0x50, 0x4e, 0x47, 0x0d, 0x0a, 0x1a, 0x0a]);
  const view = new DataView(bytes.buffer);
  view.setUint32(8, 13);
  bytes.set([0x49, 0x48, 0x44, 0x52], 12);
  view.setUint32(16, width);
  view.setUint32(20, height);
  return bytes;
}

/// SOI, un APP0 y el SOF0 con alto y ancho.
function jpeg(width: number, height: number): Uint8Array<ArrayBuffer> {
  const bytes = new Uint8Array(96);
  bytes.set([0xff, 0xd8, 0xff, 0xe0, 0x00, 0x10]);
  bytes.set([0xff, 0xc0, 0x00, 0x11, 0x08, height >> 8, height & 0xff, width >> 8, width & 0xff], 20);
  return bytes;
}

function turn(images?: unknown): Record<string, unknown> {
  return {
    version: 1,
    clientRequestId: "55555555-5555-4555-8555-555555555555",
    modelRole: "fast",
    message: "estaba tratando de crear el juego y no me deja",
    viewContext: { kind: "none", jobIds: [], truncated: false },
    ...(images === undefined ? {} : { images }),
  };
}

Deno.test("sin la cabecera de pantallazos, un turno con imágenes se rechaza", () => {
  assertRejects(
    () => parseGatewayRequest(turn([{ mediaType: "image/png", data: base64(png(1, 1)) }])),
    "una app vieja nunca manda imágenes, y nadie las cuela sin avisar",
  );
});

Deno.test("con la cabecera, cada imagen trae su tamaño leído de la cabecera", () => {
  const parsed = parseGatewayRequest(
    turn([
      { mediaType: "image/png", data: base64(png(1568, 882)) },
      { mediaType: "image/jpeg", data: base64(jpeg(1200, 1600)) },
    ]),
    { acceptsScreenshots: true },
  );
  assertEquals(
    parsed.images?.map((image) => [image.mediaType, image.width, image.height]),
    [["image/png", 1568, 882], ["image/jpeg", 1200, 1600]],
    "el ancho y el alto salen de los bytes, no de la app",
  );
  assertEquals(parsed.message, "estaba tratando de crear el juego y no me deja", "el texto intacto");
});

Deno.test("un turno sin imágenes sigue igual con la cabecera", () => {
  const parsed = parseGatewayRequest(turn(), { acceptsScreenshots: true });
  assertEquals(parsed.images, undefined, "sin la clave");
});

Deno.test("las imágenes que no son lo que dicen o pasan los topes se rechazan", () => {
  const options = { acceptsScreenshots: true };
  const ok = { mediaType: "image/png", data: base64(png(10, 10)) };
  assertRejects(
    () => parseGatewayRequest(turn([{ mediaType: "image/jpeg", data: base64(png(10, 10)) }]), options),
    "un PNG declarado como JPEG",
  );
  assertRejects(() => parseGatewayRequest(turn([ok, ok, ok, ok, ok]), options), "cinco imágenes");
  assertRejects(() => parseGatewayRequest(turn([]), options), "una lista vacía");
  assertRejects(
    () => parseGatewayRequest(turn([{ ...ok, name: "x.png" }]), options),
    "una clave de más",
  );
  assertRejects(
    () => parseGatewayRequest(turn([{ mediaType: "image/gif", data: ok.data }]), options),
    "un tipo fuera de la lista",
  );
  assertRejects(
    () => parseGatewayRequest(turn([{ mediaType: "image/png", data: "no es base64!" }]), options),
    "texto que no es base64",
  );
  assertRejects(
    () => parseGatewayRequest(turn([{ mediaType: "image/png", data: base64(png(9000, 10)) }]), options),
    "una imagen más ancha que 8000",
  );
  const tooBig = png(10, 10);
  const huge = new Uint8Array(1024 * 1024 + 1);
  huge.set(tooBig);
  assertRejects(
    () => parseGatewayRequest(turn([{ mediaType: "image/png", data: base64(huge) }]), options),
    "más de 1 MiB",
  );
});

Deno.test("el sha256 de cada imagen es el de sus bytes", async () => {
  const bytes = png(2, 2);
  const parsed = await digestGatewayImages(
    parseGatewayRequest(turn([{ mediaType: "image/png", data: base64(bytes) }]), {
      acceptsScreenshots: true,
    }),
  );
  const expected = Array.from(
    new Uint8Array(await crypto.subtle.digest("SHA-256", bytes)),
    (byte) => byte.toString(16).padStart(2, "0"),
  ).join("");
  assertEquals(parsed.images?.[0].sha256, expected, "el mismo sha256 que guardará la base");
});

Deno.test("el tamaño de un JPEG sale del primer SOF, saltando los segmentos de antes", () => {
  assertEquals(imageSize(jpeg(640, 480), "image/jpeg"), { width: 640, height: 480 }, "SOF0");
  assert(imageSize(png(1, 1), "image/jpeg") === null, "un PNG no es JPEG");
  assert(imageSize(new Uint8Array(96), "image/png") === null, "sin firma no hay tamaño");
});
