#!/usr/bin/env node

// La suite de un commit corre una vez. Las demás corridas del mismo commit
// esperan ese resultado en vez de repetirla (2026-12-16): cinco copias a la vez
// eran 25 trabajos contra los 20 que la cuenta corre juntos, y la publicación
// esperaba en esa fila.

import fs from "node:fs";
import path from "node:path";
import { fileURLToPath } from "node:url";

import {
  INTEGRITY_WORKFLOW_PATH,
  IntegrityQualificationError,
} from "./verify_integrity_qualification.mjs";

const COMMIT_PATTERN = /^[0-9a-f]{40}$/u;
const REPOSITORY_PATTERN = /^[A-Za-z0-9_.-]+\/[A-Za-z0-9_.-]+$/u;
const MAX_RESPONSE_BYTES = 2 * 1024 * 1024;

function fail(message) {
  throw new IntegrityQualificationError(message);
}

/// Sólo cuenta el gate de este repositorio, de este commit y de esta rama.
export function ownGateRuns(runs, { repository, headSha, branch }) {
  return (Array.isArray(runs) ? runs : []).filter(
    (run) =>
      run &&
      run.repository?.full_name === repository &&
      run.head_repository?.full_name === repository &&
      run.path === INTEGRITY_WORKFLOW_PATH &&
      run.name === "ERP Integrity Gate" &&
      run.head_sha === headSha &&
      run.head_branch === branch &&
      (run.event === "push" || run.event === "workflow_dispatch"),
  );
}

/// Qué dicen las corridas de este commit: `passed`, `running`, `failed` o
/// `missing`. Una que pasó vale aunque otra siga o se haya caído.
export function gateVerdict(runs) {
  if (runs.length === 0) return { state: "missing" };
  const newestFirst = [...runs].sort((a, b) => Number(b.id) - Number(a.id));
  const passed = newestFirst.find(
    (run) => run.status === "completed" && run.conclusion === "success",
  );
  if (passed) return { state: "passed", run: passed };
  const running = newestFirst.find((run) => run.status !== "completed");
  if (running) return { state: "running", run: running };
  return { state: "failed", run: newestFirst[0] };
}

export async function listGateRuns({
  repository,
  headSha,
  token,
  apiUrl = "https://api.github.com",
  request = globalThis.fetch,
}) {
  const base = String(apiUrl).replace(/\/+$/u, "");
  const workflow = path.basename(INTEGRITY_WORKFLOW_PATH);
  const response = await request(
    `${base}/repos/${repository}/actions/workflows/${workflow}/runs` +
      `?head_sha=${headSha}&per_page=50`,
    {
      headers: {
        Accept: "application/vnd.github+json",
        Authorization: `Bearer ${token}`,
        "X-GitHub-Api-Version": "2022-11-28",
      },
    },
  ).catch(() => null);
  if (!response?.ok) return null;
  const text = await response.text();
  if (Buffer.byteLength(text, "utf8") > MAX_RESPONSE_BYTES) return null;
  try {
    return JSON.parse(text)?.workflow_runs ?? null;
  } catch {
    return null;
  }
}

export async function awaitCommitIntegrity({
  repository,
  headSha,
  branch,
  token,
  apiUrl,
  request,
  waitSeconds = 3000,
  findSeconds = 180,
  pollSeconds = 20,
  sleep = (ms) => new Promise((resolve) => setTimeout(resolve, ms)),
  now = () => Date.now(),
}) {
  if (!REPOSITORY_PATTERN.test(repository ?? "")) {
    fail("Expected repository identity is invalid.");
  }
  if (!COMMIT_PATTERN.test(headSha ?? "")) {
    fail("Expected integrity commit is invalid.");
  }
  if (typeof branch !== "string" || branch.length < 1) {
    fail("Expected integrity branch is invalid.");
  }
  if (typeof token !== "string" || token.length < 1) {
    fail("GITHUB_TOKEN is required to look for the ERP Integrity Gate.");
  }
  const startedAt = now();
  let seen = false;
  for (;;) {
    // Un corte de GitHub no es un «no existe»: se vuelve a preguntar.
    const listed = await listGateRuns({
      repository, headSha, token, apiUrl, request,
    });
    const verdict = listed === null
      ? { state: "unknown" }
      : gateVerdict(ownGateRuns(listed, { repository, headSha, branch }));
    if (verdict.state === "passed" || verdict.state === "failed") {
      return verdict;
    }
    if (verdict.state === "running") seen = true;
    const elapsed = (now() - startedAt) / 1000;
    if (!seen && elapsed >= findSeconds) return { state: "missing" };
    if (elapsed >= waitSeconds) {
      fail("The ERP Integrity Gate of this commit did not finish in time.");
    }
    await sleep(pollSeconds * 1000);
  }
}

function parseArguments(argv) {
  let waitSeconds = 3000;
  for (let index = 0; index < argv.length; index += 2) {
    if (argv[index] !== "--wait-seconds") {
      fail("Usage: await_commit_integrity.mjs [--wait-seconds <seconds>]");
    }
    if (!/^[0-9]{1,4}$/u.test(argv[index + 1] ?? "")) {
      fail("--wait-seconds must be seconds.");
    }
    waitSeconds = Number(argv[index + 1]);
  }
  return { waitSeconds };
}

export async function main({
  argv = process.argv.slice(2),
  env = process.env,
  stdout = process.stdout,
  stderr = process.stderr,
  ...options
} = {}) {
  try {
    const { waitSeconds } = parseArguments(argv);
    const { state, run } = await awaitCommitIntegrity({
      repository: env.GITHUB_REPOSITORY,
      headSha: env.GITHUB_SHA,
      branch: env.GITHUB_REF_NAME,
      token: env.GITHUB_TOKEN,
      apiUrl: env.GITHUB_API_URL,
      waitSeconds,
      ...options,
    });
    if (state === "failed") {
      fail(`ERP Integrity Gate run ${run.id} of this commit did not pass.`);
    }
    if (env.GITHUB_OUTPUT) {
      fs.appendFileSync(env.GITHUB_OUTPUT, `passed=${state === "passed"}\n`);
    }
    stdout.write(
      state === "passed"
        ? `ERP Integrity Gate run ${run.id} already covers this commit.\n`
        : "This commit has no ERP Integrity Gate run; its own copy will run.\n",
    );
    return 0;
  } catch (error) {
    stderr.write(
      `${
        error instanceof IntegrityQualificationError
          ? error.message
          : "Looking for the ERP Integrity Gate failed safely."
      }\n`,
    );
    return 1;
  }
}

const currentFile = fileURLToPath(import.meta.url);
if (process.argv[1] && path.resolve(process.argv[1]) === currentFile) {
  process.exitCode = await main();
}
