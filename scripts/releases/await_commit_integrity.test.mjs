import assert from "node:assert/strict";
import fs from "node:fs";
import os from "node:os";
import path from "node:path";
import test from "node:test";

import { awaitCommitIntegrity, main } from "./await_commit_integrity.mjs";

const repository = "owner/repo";
const headSha = "a".repeat(40);
const branch = "main";

function run(overrides = {}) {
  return {
    id: 10,
    name: "ERP Integrity Gate",
    path: ".github/workflows/erp-integrity-gate.yml",
    event: "push",
    status: "completed",
    conclusion: "success",
    head_sha: headSha,
    head_branch: branch,
    repository: { full_name: repository },
    head_repository: { full_name: repository },
    ...overrides,
  };
}

/// Cada consulta devuelve la siguiente respuesta; la última se repite. Un
/// `null` es un corte de GitHub.
function harness(answers) {
  let calls = 0;
  let clock = 0;
  return {
    calls: () => calls,
    clock: () => clock,
    options: {
      repository,
      headSha,
      branch,
      token: "token",
      now: () => clock,
      sleep: async (ms) => {
        clock += ms;
      },
      request: async (url) => {
        assert.match(url, new RegExp(`head_sha=${headSha}`));
        const answer = answers[Math.min(calls, answers.length - 1)];
        calls += 1;
        if (answer === null) throw new Error("offline");
        return new Response(JSON.stringify({ workflow_runs: answer }));
      },
    },
  };
}

test("un gate que ya pasó se usa al tiro", async () => {
  const h = harness([[run()]]);
  const verdict = await awaitCommitIntegrity(h.options);
  assert.equal(verdict.state, "passed");
  assert.equal(h.calls(), 1);
});

test("uno que todavía corre se espera", async () => {
  const going = [run({ status: "in_progress", conclusion: null })];
  const h = harness([going, going, [run()]]);
  const verdict = await awaitCommitIntegrity(h.options);
  assert.equal(verdict.state, "passed");
  assert.equal(h.clock(), 40_000);
});

test("uno que no pasó detiene la corrida", async () => {
  const h = harness([[run({ conclusion: "failure" })]]);
  assert.equal((await awaitCommitIntegrity(h.options)).state, "failed");
});

test("repetido hasta pasar, vale el que pasó", async () => {
  const h = harness([[run({ id: 11, conclusion: "failure" }), run()]]);
  const verdict = await awaitCommitIntegrity(h.options);
  assert.equal(verdict.state, "passed");
  assert.equal(verdict.run.id, 10);
});

test("sin gate en tres minutos, corre su propia copia", async () => {
  const h = harness([[]]);
  assert.equal((await awaitCommitIntegrity(h.options)).state, "missing");
  assert.equal(h.clock(), 180_000);
});

test("uno que aparece tarde igual se encuentra", async () => {
  const h = harness([[], [], [run({ status: "queued", conclusion: null })], [run()]]);
  assert.equal((await awaitCommitIntegrity(h.options)).state, "passed");
});

test("un corte de GitHub no se lee como «no existe»", async () => {
  const going = [run({ status: "in_progress", conclusion: null })];
  const h = harness([going, ...Array(12).fill(null), [run()]]);
  assert.equal((await awaitCommitIntegrity(h.options)).state, "passed");
});

test("el gate de otro commit, otra rama u otro repositorio no sirve", async () => {
  const h = harness([[
    run({ head_sha: "b".repeat(40) }),
    run({ head_branch: "otra" }),
    run({ head_repository: { full_name: "otro/repo" } }),
    run({ event: "pull_request" }),
    run({ path: ".github/workflows/otro.yml" }),
  ]]);
  assert.equal((await awaitCommitIntegrity(h.options)).state, "missing");
});

test("uno que no termina a tiempo detiene la corrida", async () => {
  const h = harness([[run({ status: "in_progress", conclusion: null })]]);
  await assert.rejects(
    awaitCommitIntegrity({ ...h.options, waitSeconds: 60 }),
    /did not finish in time/u,
  );
});

test("le dice al siguiente trabajo si hace falta una copia", async () => {
  const dir = fs.mkdtempSync(path.join(os.tmpdir(), "commit-integrity-"));
  const quiet = { write: () => {} };
  const call = async (answers) => {
    const output = path.join(dir, `${Math.random()}`);
    fs.writeFileSync(output, "");
    const { request, now, sleep } = harness(answers).options;
    const code = await main({
      argv: [],
      env: {
        GITHUB_REPOSITORY: repository,
        GITHUB_SHA: headSha,
        GITHUB_REF_NAME: branch,
        GITHUB_TOKEN: "token",
        GITHUB_OUTPUT: output,
      },
      stdout: quiet,
      stderr: quiet,
      request,
      now,
      sleep,
    });
    return [code, fs.readFileSync(output, "utf8")];
  };
  assert.deepEqual(await call([[run()]]), [0, "passed=true\n"]);
  assert.deepEqual(await call([[]]), [0, "passed=false\n"]);
  assert.deepEqual(await call([[run({ conclusion: "cancelled" })]]), [1, ""]);
  fs.rmSync(dir, { recursive: true });
});
