import { assertEquals, assertStringIncludes } from "https://deno.land/std@0.224.0/assert/mod.ts";
import {
  cameraLookRequest,
  cameraShots,
  cameraView,
  MAX_LOOK_BYTES,
  parseCameraLook,
} from "./bike_camera_look.ts";

const jpeg = "/9j/4AAQSkZJRgABAQAAAQ==";

Deno.test("sólo entra un cuadro chico de una de las dos piezas", () => {
  for (const shot of cameraShots) {
    assertEquals(parseCameraLook(JSON.stringify({ shot, photo: jpeg })), { shot, photo: jpeg });
    // Sin cuadro es el aviso de que viene.
    assertEquals(parseCameraLook(JSON.stringify({ shot })), { shot, photo: null });
  }
  for (
    const raw of [
      "",
      "[]",
      "null",
      JSON.stringify({ shot: "full", photo: jpeg }),
      JSON.stringify({ shot: "cockpit", photo: "iVBORw0KGgo=" }),
      JSON.stringify({ shot: "cockpit", photo: "https://example.com/a.jpg" }),
      JSON.stringify({ shot: "cockpit", photo: `/9j/${"A".repeat(MAX_LOOK_BYTES)}` }),
    ]
  ) {
    assertEquals(parseCameraLook(raw), null, raw.slice(0, 60));
  }
});

Deno.test("cada pieza pregunta por la suya y pide una palabra", () => {
  const [drivetrain, cockpit] = cameraShots.map((shot) => cameraLookRequest(shot, jpeg));
  assertStringIncludes(drivetrain.system as string, "cambio trasero");
  assertStringIncludes(cockpit.system as string, "manilla de freno");
  for (const request of [drivetrain, cockpit]) {
    assertEquals(request.thinking, { type: "disabled" });
    assertEquals("model" in request, false, "el modelo lo dice la base");
    assertEquals((request.max_tokens as number) <= 16, true);
  }
});

Deno.test("lo que no es una de las tres palabras no dispara", () => {
  const said = (text: string) => cameraView({ content: [{ type: "text", text }] });
  assertEquals(said("cerca"), "part");
  assertEquals(said("Cerca."), "part");
  assertEquals(said("lejos"), "far");
  assertEquals(said("otra"), "other");
  assertEquals(said("No se ve bien"), null);
  assertEquals(said("cercano"), null);
  assertEquals(cameraView({}), null);
});
