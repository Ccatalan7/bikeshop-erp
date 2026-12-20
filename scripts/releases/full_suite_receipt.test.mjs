#!/usr/bin/env node

// Preparar una versión exige la suite completa sobre ese mismo código
// (1.0.141, 2026-12-19). Se prueba el guion real en un repositorio de paso.

import assert from "node:assert/strict";
import { spawnSync } from "node:child_process";
import { chmod, mkdir, mkdtemp, rm, writeFile } from "node:fs/promises";
import os from "node:os";
import path from "node:path";
import test from "node:test";
import { fileURLToPath } from "node:url";

const script = fileURLToPath(
  new URL("./full_suite_receipt.sh", import.meta.url),
);

async function repository(t, { gate = "0" } = {}) {
  const root = await mkdtemp(path.join(os.tmpdir(), "vinabike-suite-"));
  t.after(() => rm(root, { recursive: true, force: true }));
  const bin = path.join(root, ".bin");
  await mkdir(bin);
  // GitHub contesta cuántas corridas verdes tiene el commit.
  await writeFile(path.join(bin, "gh"), `#!/bin/bash\necho ${gate}\n`);
  await chmod(path.join(bin, "gh"), 0o755);
  const run = (command, args, env = {}) =>
    spawnSync(command, args, {
      cwd: root,
      encoding: "utf8",
      env: {
        ...process.env,
        PATH: `${bin}:${process.env.PATH}`,
        FULL_SUITE_ACKNOWLEDGED: "",
        GIT_CONFIG_GLOBAL: "/dev/null",
        GIT_CONFIG_NOSYSTEM: "1",
        ...env,
      },
    });
  const git = (...args) => {
    const result = run("git", [
      "-c",
      "user.name=t",
      "-c",
      "user.email=t@example.invalid",
      ...args,
    ]);
    assert.equal(result.status, 0, result.stderr);
  };
  await mkdir(path.join(root, "lib"));
  await writeFile(path.join(root, ".gitignore"), ".bin/\n.dart_tool/\n");
  await writeFile(path.join(root, "lib/a.dart"), "final a = 1;\n");
  await writeFile(path.join(root, "pubspec.yaml"), "version: 1.0.0\n");
  git("init", "-q");
  git("add", "-A");
  git("commit", "-qm", "uno");
  return {
    root,
    git,
    write: (file, text) => writeFile(path.join(root, file), text),
    receipt: (mode, env) => run("bash", [script, mode], env),
  };
}

test("sin una suite en verde no se prepara", async (t) => {
  const { receipt } = await repository(t);
  const result = receipt("--check");
  assert.equal(result.status, 1);
  assert.match(result.stderr, /no hay una suite completa en verde/);
  assert.match(result.stderr, /run_flutter_test_gate\.sh/);
});

test("vale para el mismo código, con o sin commit", async (t) => {
  const { write, git, receipt } = await repository(t);
  await write("lib/a.dart", "final a = 2;\n");
  assert.equal(receipt("--write").status, 0);
  assert.equal(receipt("--check").status, 0);
  git("commit", "-qam", "dos");
  assert.equal(receipt("--check").status, 0);
});

test("un cambio posterior la invalida y se nombra", async (t) => {
  const { write, receipt } = await repository(t);
  assert.equal(receipt("--write").status, 0);
  await write("lib/nuevo.dart", "final b = 1;\n");
  const result = receipt("--check");
  assert.equal(result.status, 1);
  assert.match(result.stderr, /lib\/nuevo\.dart/);
});

test("la versión que escribe la preparación no cuenta", async (t) => {
  const { write, receipt } = await repository(t);
  assert.equal(receipt("--write").status, 0);
  await write("pubspec.yaml", "version: 1.0.1\n");
  assert.equal(receipt("--check").status, 0);
});

test("vale la que ya pasó en GitHub, sólo con el árbol limpio", async (t) => {
  const { write, receipt } = await repository(t, { gate: "1" });
  assert.equal(receipt("--check").status, 0);
  await write("lib/a.dart", "final a = 3;\n");
  assert.equal(receipt("--check").status, 1);
});

test("repetir una preparación rechazada no pide la suite otra vez", async (t) => {
  const { root, write, receipt } = await repository(t, { gate: "1" });
  await write("pubspec.yaml", "version: 1.0.1\n");
  await mkdir(path.join(root, "docs/releases/changes"), { recursive: true });
  await write("docs/releases/changes/version-1.0.1.json", "{}\n");
  assert.equal(receipt("--check").status, 0);
});

test("se puede seguir diciendo por qué", async (t) => {
  const { receipt } = await repository(t);
  const result = receipt("--check", {
    FULL_SUITE_ACKNOWLEDGED: "sólo cambió una prueba, y pasa",
  });
  assert.equal(result.status, 0);
  assert.match(result.stderr, /sólo cambió una prueba, y pasa/);
});

test("no toca el índice de quien trabaja", async (t) => {
  const { root, write, receipt } = await repository(t);
  await write("lib/a.dart", "final a = 4;\n");
  receipt("--write");
  const staged = spawnSync("git", ["diff", "--cached", "--name-only"], {
    cwd: root,
    encoding: "utf8",
  });
  assert.equal(staged.stdout, "");
});
