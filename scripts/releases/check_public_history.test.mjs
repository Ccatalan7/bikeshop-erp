import assert from "node:assert/strict";
import { execFileSync, spawnSync } from "node:child_process";
import { mkdtemp, rm, writeFile } from "node:fs/promises";
import os from "node:os";
import path from "node:path";
import test from "node:test";
import { fileURLToPath } from "node:url";

const script = path.join(
  path.dirname(fileURLToPath(import.meta.url)),
  "check_public_history.sh",
);

async function repoWith(commits) {
  const dir = await mkdtemp(path.join(os.tmpdir(), "public-history-"));
  const git = (args, env = {}) =>
    execFileSync("git", args, {
      cwd: dir,
      env: { ...process.env, ...env },
      encoding: "utf8",
    }).trim();
  git(["init", "-q"]);
  const identity = {
    GIT_AUTHOR_NAME: "Repo",
    GIT_AUTHOR_EMAIL: "repo@example.com",
    GIT_COMMITTER_NAME: "Repo",
    GIT_COMMITTER_EMAIL: "repo@example.com",
  };
  await writeFile(path.join(dir, "base.txt"), "base\n");
  git(["add", "base.txt"]);
  git(["commit", "-q", "-m", "base"], identity);
  const base = git(["rev-parse", "HEAD"]);
  for (const [index, commit] of commits.entries()) {
    await writeFile(path.join(dir, `f${index}.txt`), `${index}\n`);
    git(["add", `f${index}.txt`]);
    git(["commit", "-q", "-m", commit.message], { ...identity, ...commit.env });
  }
  return { dir, range: `${base}..HEAD` };
}

function check({ dir, range }) {
  return spawnSync("bash", [script, range], { cwd: dir, encoding: "utf8" });
}

test("the repository identity and a route that names /home pass", async (t) => {
  const repo = await repoWith([
    { message: "Tienda: vinabike.cl/home/ofertas vuelve a la portada" },
  ]);
  t.after(() => rm(repo.dir, { recursive: true, force: true }));
  const result = check(repo);
  assert.equal(result.status, 0, result.stderr);
});

test("a commit signed with the computer's name is refused", async (t) => {
  const repo = await repoWith([
    {
      message: "Registro de cambio",
      env: {
        GIT_AUTHOR_NAME: "Usuario",
        GIT_AUTHOR_EMAIL: "Usuario@Equipo.lan",
        GIT_COMMITTER_NAME: "Usuario",
        GIT_COMMITTER_EMAIL: "Usuario@Equipo.lan",
      },
    },
  ]);
  t.after(() => rm(repo.dir, { recursive: true, force: true }));
  const result = check(repo);
  assert.equal(result.status, 1);
  assert.match(result.stderr, /computer's own name/);
});

test("a cherry-pick that keeps the author but not the committer is refused", async (t) => {
  const repo = await repoWith([
    {
      message: "R-08: el correo",
      env: {
        GIT_COMMITTER_NAME: "Usuario",
        GIT_COMMITTER_EMAIL: "Usuario@Equipo.local",
      },
    },
  ]);
  t.after(() => rm(repo.dir, { recursive: true, force: true }));
  assert.equal(check(repo).status, 1);
});

test("a merge message with a disk path is refused", async (t) => {
  const repo = await repoWith([
    {
      message:
        "Merge branch 'claude/rama' of /Users/alguien/Dev/repo into release",
    },
  ]);
  t.after(() => rm(repo.dir, { recursive: true, force: true }));
  const result = check(repo);
  assert.equal(result.status, 1);
  assert.match(result.stderr, /path of this disk/);
});

test("without a range it explains its use", () => {
  const result = spawnSync("bash", [script], { encoding: "utf8" });
  assert.equal(result.status, 2);
});
