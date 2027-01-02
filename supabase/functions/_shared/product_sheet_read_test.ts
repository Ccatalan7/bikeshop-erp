import {
  assert,
  assertEquals,
  assertStringIncludes,
} from "https://deno.land/std@0.224.0/assert/mod.ts";
import {
  fieldLine,
  parseSheetInput,
  parseSheetTicket,
  readProductSheet,
  type SheetInput,
  sheetRequest,
} from "./product_sheet_read.ts";

type Json = Record<string, unknown>;

const taken = {
  tenant_id: "5443b130-0000-4000-8000-000000000000",
  model: null,
  product: { name: "Adaptador de freno IS F180/R160", brand: "Marca" },
  family: { key: "brake_mount_adapter", name: "Adaptador de freno" },
  families: { brake_mount_adapter: "Adaptador de freno", brake_caliper: "Cáliper" },
  fields: [
    {
      field: "frame_mount",
      label: "Va en un cuadro u horquilla",
      type: "single_select",
      options: ["IS (International Standard)", "Post Mount (PM)"],
      matters: true,
    },
    { field: "adapter_front_rotor_mm", label: "Disco adelante", type: "number", unit: "mm" },
    {
      field: "rotor_from_mm",
      label: "Montaje original para disco de",
      type: "number",
      unit: "mm",
      only_when: { field: "frame_mount", is: ["Post Mount", "Flat Mount"] },
    },
  ],
  written: { frame_mount: "International Standard" },
  photos: ["https://example.invalid/a.jpg", "http://example.invalid/b.jpg"],
};
const input = parseSheetInput(taken) as SheetInput;
const answer = (body: unknown, stop = "end_turn"): Json => ({
  stop_reason: stop,
  content: [{ type: "thinking", thinking: "" }, { type: "text", text: JSON.stringify(body) }],
});
const reading = {
  family: "brake_mount_adapter",
  brand: "Marca",
  model: "",
  facts: [
    { field: "adapter_front_rotor_mm", value: " 180 ", from: "nombre", sure: true },
    { field: "adapter_front_rotor_mm", value: "160", from: "foto", sure: true },
    { field: "otro_campo", value: "x", from: "nombre", sure: true },
    { field: "frame_mount", value: "", from: "nombre", sure: true },
  ],
  doubts: [{ say: "La foto es de un cáliper", about: "foto" }],
};

Deno.test("a ticket is a uuid and 64 hex characters", () => {
  const token = "a".repeat(64);
  const read_id = "5443b130-0000-4000-8000-000000000000";
  assertEquals(parseSheetTicket({ read_id, token }), { readId: read_id, token });
  assertEquals(parseSheetTicket({ read_id, token: "corto" }), null);
  assertEquals(parseSheetTicket(null), null);
});

Deno.test("the request carries the product, its fields and only https photos", () => {
  const request = sheetRequest(input);
  const content = (request.messages as Json[])[0].content as Json[];
  assertEquals(content.filter((block) => block.type === "image").length, 1);
  const text = String(content.at(-1)?.text);
  assertStringIncludes(text, "Adaptador de freno IS F180/R160");
  assertStringIncludes(text, "only_when: frame_mount es Post Mount o Flat Mount");
  assert(!text.includes("5443b130"), "nothing of the shop goes out");
  assert(!("model" in request), "the model is the database's call");
  assertStringIncludes(fieldLine(input.fields[1]), "(number, mm)");
});

Deno.test("a measure says which ones exist, how far it goes or how it is written", () => {
  const field = { field: "x", label: "Medida" };
  assertStringIncludes(
    fieldLine({ ...field, type: "number", unit: "mm", options: ["584", "622"] }),
    "(number, mm). options: 584 | 622",
  );
  assertStringIncludes(
    fieldLine({ ...field, type: "number", unit: "mm", range: [70, 320] }),
    "va de 70 a 320",
  );
  assertStringIncludes(
    fieldLine({ ...field, type: "text", written_like: "54-622" }),
    "se escribe como 54-622",
  );
});

Deno.test("only facts of its own sheet come back, once each", async () => {
  const { reading: read, failure } = await readProductSheet(
    () => Promise.resolve(answer(reading)),
    input,
  );
  assertEquals(failure, null);
  assertEquals(read?.facts, [{
    field: "adapter_front_rotor_mm",
    value: "180",
    from: "nombre",
    sure: true,
  }]);
  assertEquals(read?.doubts, ["La foto es de un cáliper"]);
});

Deno.test("a piece of another kind says so and fills nothing", async () => {
  const { reading: read } = await readProductSheet(
    () => Promise.resolve(answer({ ...reading, family: "brake_caliper" })),
    input,
  );
  assertEquals(read?.facts, []);
  assertStringIncludes(read?.doubts[0] ?? "", "Parece «Cáliper»");
});

Deno.test("a photo that no longer opens does not leave the product without a sheet", async () => {
  const asked: number[] = [];
  const { reading: read } = await readProductSheet((request) => {
    const content = (request.messages as Json[])[0].content as Json[];
    asked.push(content.length);
    return content.length > 1
      ? Promise.reject(Object.assign(new Error("Unable to download the file"), { status: 400 }))
      : Promise.resolve(answer(reading));
  }, input);
  assertEquals(asked, [2, 1]);
  assertEquals(read?.facts.length, 1);
});

Deno.test("what did not finish or cannot be read is a failure, not an empty sheet", async () => {
  assertEquals(
    (await readProductSheet(() => Promise.resolve(answer(reading, "max_tokens")), input)).failure,
    "respuesta_cortada",
  );
  assertEquals(
    (await readProductSheet(
      () =>
        Promise.resolve({
          stop_reason: "end_turn",
          content: [{ type: "text", text: "no es json" }],
        }),
      input,
    )).failure,
    "respuesta_invalida",
  );
});
