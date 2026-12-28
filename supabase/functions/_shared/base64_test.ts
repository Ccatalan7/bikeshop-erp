import { assert, assertEquals } from "jsr:@std/assert@1";
import { encodeBase64 } from "https://deno.land/std@0.224.0/encoding/base64.ts";
import { base64Of } from "./base64.ts";

const noise = (size: number) => {
  const bytes = new Uint8Array(size);
  for (let at = 0; at < size; at += 65_536) {
    crypto.getRandomValues(bytes.subarray(at, Math.min(size, at + 65_536)));
  }
  return bytes;
};

Deno.test("dice lo mismo que la biblioteca, también en los bordes de cada trozo", () => {
  for (const size of [0, 1, 2, 3, 4, 32_765, 32_766, 32_767, 65_532, 65_533, 100_001]) {
    const bytes = noise(size);
    assertEquals(base64Of(bytes), encodeBase64(bytes), `${size} bytes`);
  }
});

Deno.test("las ocho fotos de una bici no ocupan más de lo que pesan sus textos", () => {
  // Lo que pesaban las que botaron la lectura el 2026-12-28.
  const photos = [1.32, 1.49, 0.79, 0.47, 0.34, 0.36, 0.52, 0.5].map((mb) => noise(mb * 1e6));
  const before = Deno.memoryUsage().heapUsed;
  const texts = photos.map(base64Of);
  const grew = (Deno.memoryUsage().heapUsed - before) / 1e6;
  assertEquals(texts.length, 8);
  // Con la biblioteca eran 247.
  assert(grew < 90, `creció ${Math.round(grew)} MB`);
});

Deno.test("ninguna función pasa una foto a base64 con la biblioteca", async () => {
  const root = new URL("../", import.meta.url);
  const guilty: string[] = [];
  const walk = async (folder: URL) => {
    for await (const entry of Deno.readDir(folder)) {
      const here = new URL(`${entry.name}${entry.isDirectory ? "/" : ""}`, folder);
      if (entry.isDirectory) await walk(here);
      else if (/(?<!_test)\.ts$/.test(entry.name)) {
        const code = await Deno.readTextFile(here);
        if (/import\s*\{[^}]*\bencodeBase64\b[^}]*\}\s*from\s*["'][^"']*encoding/.test(code)) {
          guilty.push(here.pathname.slice(root.pathname.length));
        }
      }
    }
  };
  await walk(root);
  assertEquals(guilty, []);
});
