#!/usr/bin/env node

// La suite completa corre en GitHub antes de mover `main` (2026-12-20). Se
// prueba el guion real contra un `origin` de paso y un GitHub de mentira.

import assert from "node:assert/strict";
import { spawnSync } from "node:child_process";
import { existsSync, readFileSync } from "node:fs";
import { chmod, mkdir, mkdtemp, rm, writeFile } from "node:fs/promises";
import os from "node:os";
import path from "node:path";
import test from "node:test";
import { fileURLToPath } from "node:url";

const script = fileURLToPath(new URL("./gate_candidate.sh", import.meta.url));

// Anota cada llamada y, cuando le piden una corrida, qué etiquetas tiene origin.
const fakeGh = `#!/bin/bash
dir="$(dirname "$0")"
echo "$*" >> "$dir/calls"
case "$1 $2" in
  'workflow run')
    git ls-remote --tags origin > "$dir/tags"
    cp "$dir/after.json" "$dir/runs.json" ;;
  'run list') cat "$dir/runs.json" ;;
  'run view')
    if [[ "$*" == *--log-failed* ]]; then cat "$dir/log"
    else cat "$dir/run.json"; fi ;;
esac
`;

async function candidate(
  t,
  { runs = [], conclusion = "success", log = "", leak = false, person = "" } = {},
) {
  const root = await mkdtemp(path.join(os.tmpdir(), "vinabike-candidate-"));
  t.after(() => rm(root, { recursive: true, force: true }));
  const origin = path.join(root, "origin.git");
  const work = path.join(root, "work");
  const bin = path.join(root, "bin");
  await mkdir(work);
  await mkdir(bin);
  await writeFile(path.join(bin, "gh"), fakeGh);
  await writeFile(path.join(bin, "gitleaks"), `#!/bin/bash\nexit ${leak ? 1 : 0}\n`);
  await chmod(path.join(bin, "gh"), 0o755);
  await chmod(path.join(bin, "gitleaks"), 0o755);
  await writeFile(path.join(bin, "people.csv"), `kind,value\nname,${person}\n`);
  await writeFile(path.join(bin, "runs.json"), JSON.stringify(runs));
  const done = { status: "completed", conclusion };
  await writeFile(
    path.join(bin, "after.json"),
    JSON.stringify([{ databaseId: 70, ...done }, ...runs]),
  );
  await writeFile(path.join(bin, "run.json"), JSON.stringify(done));
  await writeFile(path.join(bin, "log"), log);

  const run = (command, args) =>
    spawnSync(command, args, {
      cwd: work,
      encoding: "utf8",
      env: {
        ...process.env,
        PATH: `${bin}:${process.env.PATH}`,
        GATE_CANDIDATE_POLL_SECONDS: "0",
        PERSONAL_DATA_CSV: path.join(bin, "people.csv"),
        GIT_CONFIG_GLOBAL: "/dev/null",
        GIT_CONFIG_NOSYSTEM: "1",
      },
    });
  const git = (...args) => {
    const result = run("git", args);
    assert.equal(result.status, 0, result.stderr);
    return result.stdout.trim();
  };
  git("init", "-q", "--bare", origin);
  git("init", "-q", "-b", "main");
  git("config", "user.name", "t");
  git("config", "user.email", "t@example.invalid");
  git("remote", "add", "origin", origin);
  await writeFile(path.join(work, "a.txt"), "uno\n");
  git("add", "-A");
  git("commit", "-qm", "uno");
  git("push", "-q", "origin", "main");
  await writeFile(path.join(work, "a.txt"), "dos\n");
  git("commit", "-qam", "dos");

  const read = (name) => {
    const file = path.join(bin, name);
    return existsSync(file) ? readFileSync(file, "utf8") : "";
  };
  return {
    work,
    git,
    head: git("rev-parse", "HEAD"),
    main: git("rev-parse", "origin/main"),
    run: () => run("bash", [script]),
    calls: () => read("calls"),
    tagsWhenAsked: () => read("tags"),
    remoteTags: () => git("ls-remote", "--tags", "origin"),
    remoteMain: () => git("ls-remote", "origin", "refs/heads/main").split("\t")[0],
  };
}

test("prueba el commit con una etiqueta que no queda, sin mover main", async (t) => {
  const c = await candidate(t);
  const result = c.run();
  assert.equal(result.status, 0, result.stderr);
  assert.match(c.tagsWhenAsked(), new RegExp(`^${c.head}\\trefs/tags/candidate-`, "u"));
  assert.match(c.calls(), new RegExp(`workflow run .*expected_commit=${c.head}`, "u"));
  assert.equal(c.remoteTags(), "");
  assert.equal(c.remoteMain(), c.main);
});

test("si no pasa, nombra la prueba, termina mal y borra la etiqueta", async (t) => {
  const c = await candidate(t, {
    conclusion: "failure",
    log:
      "gate 0\tRun\t2026-12-20T08:17:59Z [gate] Flutter tests failed.\n" +
      "gate 0\tRun\t2026-12-20T08:17:59Z FAILED: local filters use RowSearch\n" +
      "gate 0\tRun\t2026-12-20T08:17:59Z   File: test/unit/row_search_contract_test.dart:61:3\n",
  });
  const result = c.run();
  assert.equal(result.status, 1);
  assert.match(result.stderr, /FAILED: local filters use RowSearch/u);
  assert.match(result.stderr, /row_search_contract_test\.dart:61/u);
  assert.equal(c.remoteTags(), "");
});

test("una falla sin nombre de prueba muestra el final del registro", async (t) => {
  const c = await candidate(t, {
    conclusion: "failure",
    log: "checks\tAnalyze\t2026-12-20T08:17:59Z error • Undefined name 'wrapLabel'\n",
  });
  const result = c.run();
  assert.equal(result.status, 1);
  assert.match(result.stderr, /Undefined name 'wrapLabel'/u);
});

test("con el nombre de una persona real no se sube nada", async (t) => {
  const c = await candidate(t, { person: "Cirilo Marte" });
  await writeFile(path.join(c.work, "a.txt"), "lo pidió Cirilo Marte\n");
  c.git("commit", "-qam", "tres");
  const result = c.run();
  assert.equal(result.status, 1);
  assert.match(result.stderr, /a\.txt/u);
  assert.equal(c.calls().includes("workflow run"), false);
  assert.equal(c.remoteTags(), "");
});

test("lo que ya pasó no se repite", async (t) => {
  const c = await candidate(t, {
    runs: [{ databaseId: 5, status: "completed", conclusion: "success" }],
  });
  assert.equal(c.run().status, 0);
  assert.doesNotMatch(c.calls(), /workflow run/u);
});

test("una corrida en curso se espera, no se duplica", async (t) => {
  const c = await candidate(t, {
    runs: [{ databaseId: 6, status: "in_progress", conclusion: "" }],
  });
  assert.equal(c.run().status, 0);
  assert.match(c.calls(), /run view 6/u);
  assert.doesNotMatch(c.calls(), /workflow run/u);
});

test("después de una falla, espera la corrida nueva y no la anterior", async (t) => {
  const c = await candidate(t, {
    runs: [{ databaseId: 8, status: "completed", conclusion: "failure" }],
  });
  const result = c.run();
  assert.equal(result.status, 0, result.stderr);
  assert.match(c.calls(), /run view 70/u);
  assert.doesNotMatch(c.calls(), /run view 8/u);
});

test("con cambios a medias no parte", async (t) => {
  const c = await candidate(t);
  await writeFile(path.join(c.work, "a.txt"), "tres\n");
  const result = c.run();
  assert.equal(result.status, 64);
  assert.equal(c.calls(), "");
});

test("una clave se detiene antes de subir el commit", async (t) => {
  const c = await candidate(t, { leak: true });
  assert.notEqual(c.run().status, 0);
  assert.equal(c.remoteTags(), "");
  assert.doesNotMatch(c.calls(), /workflow run/u);
});
