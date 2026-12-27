#!/usr/bin/env node

// Ningún dato de una persona real llega al repositorio público. Se prueba el
// guion real en un repositorio de paso, con una lista de datos inventados.

import assert from "node:assert/strict";
import { spawnSync } from "node:child_process";
import { mkdir, mkdtemp, rm, writeFile } from "node:fs/promises";
import os from "node:os";
import path from "node:path";
import test from "node:test";
import { fileURLToPath } from "node:url";

const script = fileURLToPath(new URL("./check_personal_data.sh", import.meta.url));

const people = [
  "name,Cirilo Marte",
  "name,Olga Inés Orqueza",
  "name,ORQUEZA Internet BRUNO",
  "name,Comercial Lindor SpA",
  "name,Juan Pérez",
  "phone,+56 9 1048 2057",
  "phone,912345678",
  "phone,56910632074",
  "email,Olga.Orqueza@example.invalid",
  "email,taller@example.invalid",
  "rut,10.482.057-K",
  "own,56910632074",
  "own,taller@example.invalid",
].join("\n");

async function repo(t) {
  const root = await mkdtemp(path.join(os.tmpdir(), "vinabike-people-test-"));
  t.after(() => rm(root, { recursive: true, force: true }));
  const list = path.join(root, "people.csv");
  await writeFile(list, `kind,value\n${people}\n`);
  const work = path.join(root, "work");
  await mkdir(work);
  const run = (command, args, env = {}) =>
    spawnSync(command, args, {
      cwd: work,
      encoding: "utf8",
      env: {
        ...process.env,
        PERSONAL_DATA_CSV: list,
        GIT_CONFIG_GLOBAL: "/dev/null",
        GIT_CONFIG_NOSYSTEM: "1",
        ...env,
      },
    });
  const git = (...args) => {
    const result = run("git", args);
    assert.equal(result.status, 0, result.stderr);
    return result.stdout.trim();
  };
  const put = async (rel, text) => {
    await mkdir(path.dirname(path.join(work, rel)), { recursive: true });
    await writeFile(path.join(work, rel), text);
  };
  git("init", "-q", "-b", "main");
  git("config", "user.name", "t");
  git("config", "user.email", "t@example.invalid");
  // Lo que ya está en `main` no es de este cambio.
  await put("docs/viejo.md", "Lo pidió Cirilo Marte.\n");
  git("add", "-A");
  git("commit", "-qm", "base");
  git("update-ref", "refs/remotes/origin/main", "HEAD");
  return { git, put, check: (...args) => run("bash", [script, ...args]), run };
}

test("un cambio sin datos de nadie pasa, aunque main ya traiga uno", async (t) => {
  const r = await repo(t);
  await r.put("docs/nuevo.md", "Lo pidió un cliente del taller.\n");
  r.git("add", "-A");
  r.git("commit", "-qm", "Un documento");
  const result = r.check();
  assert.equal(result.status, 0, result.stderr);
  assert.match(result.stdout, /Sin datos personales en lo que cambia/u);
});

test("lo encuentra en una migración, sin guardar y en el mensaje", async (t) => {
  const r = await repo(t);
  await r.put("supabase/migrations/1_x.sql", "-- como «Olga Inés Orqueza»\nselect 1;\n");
  r.git("add", "-A");
  r.git("commit", "-qm", "El caso de Cirilo Marte");
  await r.put("lib/a.dart", "// BRUNO ORQUEZA pagó\n");
  const result = r.check();
  assert.equal(result.status, 1);
  assert.match(result.stderr, /supabase\/migrations\/1_x\.sql/u);
  assert.match(result.stderr, /lib\/a\.dart/u);
  assert.match(result.stderr, /mensaje del commit [0-9a-f]{9}/u);
  assert.match(result.stderr, /3 lugar\(es\)/u);
});

test("dice dónde y cuántos, nunca quién", async (t) => {
  const r = await repo(t);
  await r.put("docs/nuevo.md", "Cirilo Marte vino dos veces.\n");
  const result = r.check();
  assert.equal(result.status, 1);
  assert.doesNotMatch(result.stdout + result.stderr, /cirilo|marte/iu);
});

test("un teléfono, un correo o un RUT cuentan como un nombre", async (t) => {
  for (const text of [
    "Llamar al +56 9 1048 2057",
    "el 910482057 no contesta",
    "buscar 1048 2057",
    "'phone': '56910482057'",
    "a olga.orqueza@example.invalid",
    "RUT 10.482.057-k",
    "rut: '10482057-K'",
  ]) {
    const r = await repo(t);
    await r.put("test/unit/a_test.dart", `// ${text}\n`);
    const result = r.check();
    assert.equal(result.status, 1, text);
    assert.doesNotMatch(result.stdout + result.stderr, /1048|olga/iu);
  }
});

test("ni una empresa, ni un relleno, ni los datos del local son de una persona", async (t) => {
  const r = await repo(t);
  await r.put(
    "docs/nuevo.md",
    "Comercial Lindor SpA. Lo recibió Olga Inés. Marte es un planeta. Juan Pérez, 912345678.\n" +
      "El local: +56 9 1063 2074, taller@example.invalid. Pedido 1048205799, $10.482.057.\n",
  );
  const result = r.check();
  assert.equal(result.status, 0, result.stderr);
});

test("las pruebas se revisan enteras cuando se pide", async (t) => {
  const r = await repo(t);
  await r.put("test/unit/a_test.dart", "const name = 'Cirilo Marte';\n");
  r.git("add", "-A");
  r.git("commit", "-qm", "una prueba");
  r.git("update-ref", "refs/remotes/origin/main", "HEAD");
  assert.equal(r.check().status, 0);
  const result = r.check("--tests");
  assert.equal(result.status, 1);
  assert.match(result.stderr, /test\/unit\/a_test\.dart/u);
  assert.doesNotMatch(result.stderr, /docs\/viejo\.md/u);
});

test("sin poder leer la base, queda pendiente", async (t) => {
  const r = await repo(t);
  const result = r.run("bash", [script], { PERSONAL_DATA_CSV: "" });
  assert.equal(result.status, 2);
  assert.match(result.stderr, /quedaron sin revisar/u);
});
