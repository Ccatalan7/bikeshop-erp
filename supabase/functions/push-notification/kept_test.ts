import { assertEquals, assertRejects } from "jsr:@std/assert@1";
import { keep } from "./kept.ts";

Deno.test("se pide una vez mientras sirve, y se pide otra cuando vence", async () => {
  let clock = 0;
  let asked = 0;
  const key = keep(
    () => Promise.resolve({ value: `llave ${++asked}`, until: clock + 60 }),
    () => clock,
  );
  assertEquals([await key.get(), await key.get()], ["llave 1", "llave 1"]);
  clock = 59;
  assertEquals(await key.get(), "llave 1");
  clock = 60;
  assertEquals(await key.get(), "llave 2");
});

Deno.test("dos avisos a la vez esperan la misma", async () => {
  let asked = 0;
  let arrives = (_: string) => {};
  const key = keep(() => {
    asked++;
    return new Promise<{ value: string; until: number }>((resolve) => {
      arrives = (value) => resolve({ value, until: Infinity });
    });
  });
  const both = [key.get(), key.get()];
  arrives("llave");
  assertEquals(await Promise.all(both), ["llave", "llave"]);
  assertEquals(asked, 1);
});

Deno.test("la que falló no queda, y la que dejó de servir se suelta", async () => {
  let asked = 0;
  const key = keep(() => {
    asked++;
    return asked === 1
      ? Promise.reject(new Error("sin red"))
      : Promise.resolve({ value: `llave ${asked}`, until: Infinity });
  });
  await assertRejects(() => key.get(), Error, "sin red");
  assertEquals(await key.get(), "llave 2");
  key.forget();
  assertEquals(await key.get(), "llave 3");
});
