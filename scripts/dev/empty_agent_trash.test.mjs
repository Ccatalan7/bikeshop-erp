// node --test scripts/dev/empty_agent_trash.test.mjs
// Borra sólo las carpetas de los agentes, y sólo cuando cumplen dos días. Todo pasa en una carpeta inventada.
import assert from "node:assert/strict";
import { spawnSync } from "node:child_process";
import {
  chmodSync,
  existsSync,
  lutimesSync,
  mkdirSync,
  mkdtempSync,
  rmSync,
  symlinkSync,
  utimesSync,
  writeFileSync,
} from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";
import { test } from "node:test";
import { fileURLToPath } from "node:url";

const script = fileURLToPath(new URL("empty_agent_trash.sh", import.meta.url));

function home(t) {
  const root = mkdtempSync(join(tmpdir(), "vaciar-"));
  t.after(() => rmSync(root, { recursive: true, force: true }));
  const trash = join(root, ".Trash");
  const ago = (days) => new Date(Date.now() - days * 86_400_000);
  const folder = (name, days) => {
    const path = join(trash, name);
    mkdirSync(join(path, "adentro"), { recursive: true });
    writeFileSync(join(path, "adentro", "algo.txt"), "x");
    utimesSync(path, ago(days), ago(days));
    return path;
  };
  mkdirSync(trash);
  const old = folder("limpieza-2020-01-01", 3);
  const fresh = folder("limpieza-2020-01-03", 1);
  const theirs = folder("Fotos de la familia", 30);
  const lookalike = folder("mi limpieza-vieja", 30);
  const outside = join(root, "Documentos");
  mkdirSync(outside);
  writeFileSync(join(outside, "carta.txt"), "x");
  const link = join(trash, "limpieza-enlace");
  symlinkSync(outside, link);
  lutimesSync(link, ago(30), ago(30));
  return { root, old, fresh, theirs, lookalike, outside, link };
}

function run(root, args, env = {}) {
  return spawnSync("bash", [script, ...args], {
    encoding: "utf8",
    env: { ...process.env, HOME: root, ...env },
  });
}

test("sin --empty sólo muestra", (t) => {
  const h = home(t);
  const result = run(h.root, []);
  assert.equal(result.status, 0, result.stderr);
  assert.match(result.stdout, /limpieza-2020-01-01 · .* · hace 3 días/);
  assert.ok(existsSync(h.old));
});

test("borra lo nuestro de dos días y nada más", (t) => {
  const h = home(t);
  const result = run(h.root, ["--empty"]);
  assert.equal(result.status, 0, result.stderr);
  assert.ok(!existsSync(h.old), "la de tres días se va");
  assert.ok(existsSync(h.fresh), "la de ayer espera");
  assert.ok(existsSync(h.theirs), "lo de una persona no se toca");
  assert.ok(existsSync(h.lookalike), "ni lo que sólo se parece");
  assert.ok(existsSync(join(h.outside, "carta.txt")), "ni lo que hay detrás de un enlace");
  assert.ok(existsSync(h.link));
});

test("--now es para una persona", (t) => {
  const h = home(t);
  assert.equal(run(h.root, ["--empty", "--now"]).status, 2);
  assert.ok(existsSync(h.fresh));
  assert.equal(run(h.root, ["--empty", "--now"], { VINABIKE_TRASH_NOW: "person" }).status, 0);
  assert.ok(!existsSync(h.fresh));
  assert.ok(existsSync(h.theirs));
});

test("sin permiso para ver la Papelera lo dice, no la da por vacía", (t) => {
  const h = home(t);
  chmodSync(join(h.root, ".Trash"), 0o300);
  const result = run(h.root, ["--empty"]);
  chmodSync(join(h.root, ".Trash"), 0o700);
  assert.equal(result.status, 1);
  assert.match(result.stderr, /no tiene permiso para ver la Papelera/);
  assert.ok(existsSync(h.old));
});
