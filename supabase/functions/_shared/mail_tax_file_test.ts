import { assertEquals, assertThrows } from "https://deno.land/std@0.224.0/assert/mod.ts";
import { readTaxFiles, taxFileText } from "./mail_tax_file.ts";

const latin = (text: string) => btoa(text);
const utf8 = (text: string) => btoa(String.fromCharCode(...new TextEncoder().encode(text)));

Deno.test("se lee con las letras que dice su primera línea", () => {
  const xml = '<?xml version="1.0" encoding="ISO-8859-1"?><NmbItem>CÁMARA Ñ</NmbItem>';
  assertEquals(taxFileText(latin(xml)), xml);
  const other = '<?xml version="1.0" encoding="utf-8"?><NmbItem>CÁMARA Ñ</NmbItem>';
  assertEquals(taxFileText(utf8(other)), other);
});

Deno.test("si no lo dice, vale lo que se pueda leer", () => {
  assertEquals(taxFileText(utf8("<a>CÁMARA</a>")), "<a>CÁMARA</a>");
  assertEquals(taxFileText(latin("<a>CÁMARA</a>")), "<a>CÁMARA</a>");
  assertEquals(
    taxFileText(latin('<?xml version="1.0" encoding="inventada-1"?><a>CÁMARA</a>')),
    '<?xml version="1.0" encoding="inventada-1"?><a>CÁMARA</a>',
  );
});

Deno.test("sin caracteres que la base no guarda, y con un tope", () => {
  assertEquals(taxFileText(utf8("\uFEFF <a>u\u0000no</a> \n")), "<a>uno</a>");
  assertThrows(() => taxFileText(latin("a".repeat(4_000_001))));
});

Deno.test("una que no baja se anota y sigue con la otra", async () => {
  const files = ["1", "2", "3"].map((part) => ({ tenant_id: "t", message_id: "m", part }));
  const saved: unknown[] = [];
  const read = await readTaxFiles({
    claim: () => Promise.resolve(files.shift() ?? null),
    download: ({ part }) =>
      part === "2"
        ? Promise.reject(new Error("Gmail 503"))
        : Promise.resolve({ data_base64: part === "3" ? "" : latin("<a/>") }),
    save: (file, xml, error) => {
      saved.push([file.part, xml, error]);
      return Promise.resolve();
    },
    goesOn: () => true,
  });
  assertEquals(read, 1);
  assertEquals(saved, [["1", "<a/>", null], ["2", null, "Gmail 503"], ["3", null, null]]);
});

Deno.test("sin tiempo no pide ninguna", async () => {
  const read = await readTaxFiles({
    claim: () => Promise.reject(new Error("no debía pedir")),
    download: () => Promise.reject(new Error("no")),
    save: () => Promise.resolve(),
    goesOn: () => false,
  });
  assertEquals(read, 0);
});
