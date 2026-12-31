import { assert, assertEquals } from "https://deno.land/std@0.168.0/testing/asserts.ts";
import {
  audioKind,
  runSpokenText,
  SPOKEN_TEXT_KEYWORDS,
  SPOKEN_TEXT_MAX_BYTES,
  type SpokenTextDependencies,
} from "./spoken_text.ts";
import type { TranscribeRequest, TranscribeResult } from "./message_transcribe.ts";

/// Un archivo que empieza así.
const starts = (...parts: (string | number)[]) =>
  new Uint8Array([
    ...parts.flatMap((part) =>
      typeof part === "string" ? [...part].map((letter) => letter.charCodeAt(0)) : [part]
    ),
    ...new Array(16).fill(0),
  ]);
const M4A = starts(0, 0, 0, 28, "ftypM4A ");

function deps(options: {
  begin?: { id?: string; error?: string } | "falla";
  heard?: TranscribeResult | "se corta";
  noKey?: boolean;
} = {}) {
  const asked: string[] = [];
  const sent: TranscribeRequest[] = [];
  const ended: [string, string, number | null][] = [];
  const all: SpokenTextDependencies = {
    begin: (place) => {
      asked.push(place);
      return options.begin === "falla"
        ? Promise.reject(new Error("42501"))
        : Promise.resolve(options.begin ?? { id: "uno" });
    },
    transcribe: options.noKey ? null : (request) => {
      sent.push(request);
      return options.heard === "se corta"
        ? Promise.reject(new Error("socket"))
        : Promise.resolve(
          options.heard ?? { text: " Primero esto. Después lo otro. ", seconds: 8, meanLogprob: -0.1 },
        );
    },
    finish: (id, outcome, seconds) => ended.push([id, outcome, seconds]),
  };
  return { all, asked, sent, ended };
}

Deno.test("lo dicho vuelve escrito y queda cómo salió, no qué se dijo", async () => {
  const { all, asked, sent, ended } = deps();
  assertEquals(await runSpokenText(all, "manual", M4A), {
    status: 200,
    body: { text: "Primero esto. Después lo otro.", quality: "usable" },
  });
  assertEquals(asked, ["manual"]);
  assertEquals([sent[0].filename, sent[0].contentType], ["audio.m4a", "audio/mp4"]);
  assertEquals(sent[0].keywords, SPOKEN_TEXT_KEYWORDS);
  assertEquals(ended, [["uno", "usable", 8]]);
});

Deno.test("lo que no se entiende lo dice, y lo dudoso también", async () => {
  const nothing = deps({ heard: { text: "  ", seconds: 3 } });
  assertEquals((await runSpokenText(nothing.all, "manual", M4A)).body, {
    text: "",
    quality: "unintelligible",
  });
  const doubtful = deps({ heard: { text: "algo", seconds: 3, meanLogprob: -1.4 } });
  assertEquals((await runSpokenText(doubtful.all, "manual", M4A)).body.quality, "uncertain");
});

Deno.test("sin permiso no se manda nada al proveedor", async () => {
  for (
    const [begin, status, error] of [
      ["falla", 403, "forbidden"],
      [{ error: "off" }, 409, "off"],
      [{ error: "too_many" }, 429, "too_many"],
      [{}, 409, "off"],
    ] as const
  ) {
    const { all, sent, ended } = deps({ begin });
    assertEquals(await runSpokenText(all, "manual", M4A), { status, body: { error } });
    assertEquals([sent.length, ended.length], [0, 0]);
  }
});

Deno.test("lo que no sirve se rechaza antes de pedir permiso", async () => {
  const cases: [string, Uint8Array, number, string][] = [
    ["El Manual", M4A, 400, "bad_place"],
    ["", M4A, 400, "bad_place"],
    ["manual", new Uint8Array(), 400, "empty_audio"],
    ["manual", new Uint8Array(SPOKEN_TEXT_MAX_BYTES + 1), 413, "too_large"],
    ["manual", starts("<!DOCTYPE html>"), 415, "unsupported_format"],
    ["manual", starts(0xff, 0xf1), 415, "unsupported_format"],
  ];
  for (const [place, bytes, status, error] of cases) {
    const { all, asked } = deps();
    assertEquals(await runSpokenText(all, place, bytes), { status, body: { error } });
    assertEquals(asked, []);
  }
  const { all, asked } = deps({ noKey: true });
  assertEquals((await runSpokenText(all, "manual", M4A)).status, 503);
  assertEquals(asked, []);
});

Deno.test("si el proveedor falla se puede reintentar, y queda por qué", async () => {
  const cut = deps({ heard: "se corta" });
  assertEquals(await runSpokenText(cut.all, "manual", M4A), {
    status: 502,
    body: { error: "network" },
  });
  assertEquals(cut.ended, [["uno", "network", null]]);
  const busy = deps({ heard: { error: "http_429", retry: true } });
  assertEquals((await runSpokenText(busy.all, "manual", M4A)).body.error, "http_429");
  // Lo que se anota calza con lo que la base acepta (`spoken_texts.outcome`).
  assert(/^[a-z0-9_]{2,60}$/.test(busy.ended[0][1]));
});

Deno.test("el formato se lee del archivo", () => {
  assertEquals(audioKind(M4A)?.extension, "m4a");
  assertEquals(audioKind(starts("OggS"))?.contentType, "audio/ogg");
  assertEquals(audioKind(starts(0x1a, 0x45, 0xdf, 0xa3))?.extension, "webm");
  assertEquals(audioKind(starts("RIFF", 1, 2, 3, 4, "WAVE"))?.extension, "wav");
  assertEquals(audioKind(starts("ID3"))?.extension, "mp3");
  assertEquals(audioKind(new Uint8Array([0, 0])), null);
});
