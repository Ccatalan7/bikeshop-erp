import { assertEquals } from "https://deno.land/std@0.168.0/testing/asserts.ts";
import { isWorkshopSession } from "./workshop_session.ts";

const URL_KEY = "SUPABASE_URL";
const ANON_KEY = "SUPABASE_ANON_KEY";

/// Corre [body] con el proyecto inventado y devuelve lo que se le preguntó a
/// la base.
async function ask(
  authorization: string | null,
  answer: () => Response,
): Promise<{ allowed: boolean; calls: Request[] }> {
  Deno.env.set(URL_KEY, "https://taller.test");
  Deno.env.set(ANON_KEY, "llave-publica");
  const calls: Request[] = [];
  const allowed = await isWorkshopSession(authorization, (input, init) => {
    calls.push(new Request(input as string, init));
    return Promise.resolve(answer());
  });
  return { allowed, calls };
}

Deno.test("entra quien tiene una ficha activa en un taller", async () => {
  const { allowed, calls } = await ask(
    "Bearer sesion",
    () => Response.json("00000000-0000-4000-8000-000000000001"),
  );
  assertEquals(allowed, true);
  assertEquals(calls.length, 1);
  assertEquals(calls[0].url, "https://taller.test/rest/v1/rpc/user_tenant_id");
  assertEquals(calls[0].headers.get("Authorization"), "Bearer sesion");
});

Deno.test("no entra una sesión sin taller ni una vencida", async () => {
  for (
    const answer of [
      () => Response.json(null),
      () => Response.json(""),
      () => Response.json({ message: "JWT expired" }, { status: 401 }),
    ]
  ) {
    assertEquals((await ask("Bearer sesion", answer)).allowed, false);
  }
});

Deno.test("sin sesión, o con la llave pública, ni se pregunta", async () => {
  for (const header of [null, "", "Bearer ", "llave", "Bearer llave-publica"]) {
    const { allowed, calls } = await ask(header, () => Response.json("taller"));
    assertEquals(allowed, false);
    assertEquals(calls.length, 0);
  }
});
