import assert from "node:assert/strict";
import { execFileSync } from "node:child_process";
import { createHash } from "node:crypto";
import { mkdir, mkdtemp, readFile, rm, writeFile } from "node:fs/promises";
import os from "node:os";
import path from "node:path";
import test from "node:test";
import { assertForwardReleaseVersion, compareVersions, desktopPublicationFromManifest, planReleaseVersion, prepareReleaseVersion } from "./release_version.mjs";

const old = "a".repeat(40), next = "b".repeat(40);
const plan = (args = {}) => planReleaseVersion({ currentVersion: "1.0.3", headCommit: next, dirty: false,
  publications: [{ version: "1.0.3", commit: old }], ...args });

test("new source advances the visible patch, even when only build counters previously advanced", () => {
  assert.equal(plan().version, "1.0.4");
  assert.equal(plan({ currentVersion: "1.0.4", publications: [{ version: "1.0.4", commit: old }] }).version, "1.0.5");
  assert.equal(plan({ dirty: true, headCommit: old }).version, "1.0.4");
  assert.equal(plan({ currentVersion: "1.1.0" }).version, "1.1.0");
  assert.equal(compareVersions("1.0.10", "1.0.9"), 1);
});

test("a new function moves the second number and starts the third over; a fix moves the third", () => {
  const at = (version) => ({ currentVersion: version, publications: [{ version, commit: old }] });
  assert.equal(plan({ ...at("1.0.155"), feature: true }).version, "1.1.0");
  assert.equal(plan(at("1.1.0")).version, "1.1.1");
  assert.equal(plan({ ...at("1.9.4"), feature: true }).version, "1.10.0", "the second number does not carry into the first");
  assert.equal(compareVersions("1.1.0", "1.0.155"), 1);
  assert.equal(plan({ ...at("1.1.0"), headCommit: old, feature: true }).version, "1.1.0", "a retry keeps its version");
});

test("same-commit retries and a lagging paired platform keep the prepared visible version", () => {
  assert.deepEqual(plan({ headCommit: old }), { version: "1.0.3", retry: true, changed: false });
  assert.equal(plan({ currentVersion: "1.0.4", headCommit: next,
    publications: [{ version: "1.0.4", commit: next }, { version: "1.0.3", commit: old }] }).version, "1.0.4");
});

test("publishing new source with the same or lower visible version is rejected", () => {
  assert.throws(() => assertForwardReleaseVersion({ version: "1.0.3", publishedVersion: "1.0.3", commit: next, publishedCommit: old }), /already published/u);
  assert.throws(() => assertForwardReleaseVersion({ version: "1.0.2", publishedVersion: "1.0.3", commit: next, publishedCommit: old }), /already published/u);
  assert.doesNotThrow(() => assertForwardReleaseVersion({ version: "1.0.3", publishedVersion: "1.0.3", commit: old, publishedCommit: old }));
  assert.doesNotThrow(() => assertForwardReleaseVersion({ version: "1.0.4", publishedVersion: "1.0.3", commit: next, publishedCommit: old }));
  assert.throws(() => plan({ currentVersion: "1.0.2" }), /behind/u);
  for (const version of ["1.0.3+78", "1.0", "1.00.3", "bad", "1.0.9007199254740992"]) assert.throws(() => compareVersions(version, "1.0.3"));
});

test("reads actual desktop manifest formats without treating native counters as visible versions", () => {
  assert.deepEqual(desktopPublicationFromManifest({ short_version: "1.0.3", bundle_version: "265", commit: old }, "macos"), { version: "1.0.3", commit: old });
  assert.deepEqual(desktopPublicationFromManifest({ release_name: "Vinabike ERP Windows 1.0.3+61", commit: old }, "windows"), { version: "1.0.3", commit: old });
  assert.throws(() => desktopPublicationFromManifest({ version: "1.0.3", commit: old }, "windows"));
});

test("preparation writes the next source version and bound metadata once; a retry leaves them intact", async (t) => {
  const repoDir = await mkdtemp(path.join(os.tmpdir(), "release-version-test-"));
  t.after(() => rm(repoDir, { recursive: true, force: true }));
  const git = (...args) => execFileSync("git", args, { cwd: repoDir, encoding: "utf8" }).trim();
  git("init", "-q"); git("config", "user.name", "Release test"); git("config", "user.email", "release-test@example.invalid");
  await writeFile(path.join(repoDir, "pubspec.yaml"), "name: fixture\nversion: 1.0.3+61\n");
  git("add", "-A"); git("commit", "-qm", "Published source"); const published = git("rev-parse", "HEAD");
  const options = { repoDir, write: true, readDesktopPublication: async () => ({ version: "1.0.3", commit: published }),
    readAndroidPublication: async () => ({ version_name: "1.0.3", build_number: 78, commit: published }) };
  assert.equal((await prepareReleaseVersion(options)).retry, true);
  await writeFile(path.join(repoDir, "new.txt"), "New reviewed implementation\n");
  const result = await prepareReleaseVersion(options);
  assert.equal(result.version, "1.0.4"); assert.equal(result.notes_base, published);
  const pubspec = await readFile(path.join(repoDir, "pubspec.yaml"), "utf8");
  assert.equal(pubspec, "name: fixture\nversion: 1.0.4+61\n");
  const recordPath = path.join(repoDir, "docs/releases/changes/version-1.0.4.json");
  const record = JSON.parse(await readFile(recordPath, "utf8"));
  assert.equal(record.scope, "internal"); assert.deepEqual(record.items, []);
  assert.equal(record.evidence[0].sha256, createHash("sha256").update(pubspec).digest("hex"));
  const before = await readFile(recordPath, "utf8");
  assert.equal((await prepareReleaseVersion(options)).changed, false);
  assert.equal(await readFile(recordPath, "utf8"), before);
});

test("an unpublished record that cites pubspec.yaml follows the version line, and only that", async (t) => {
  const repoDir = await mkdtemp(path.join(os.tmpdir(), "release-version-evidence-"));
  t.after(() => rm(repoDir, { recursive: true, force: true }));
  const git = (...args) => execFileSync("git", args, { cwd: repoDir, encoding: "utf8" }).trim();
  const hash = (text) => createHash("sha256").update(text).digest("hex");
  const directory = path.join(repoDir, "docs/releases/changes");
  const cite = (name, sha256) => writeFile(path.join(directory, name),
    JSON.stringify({ evidence: [{ path: "lib/a.dart", sha256: hash("a") }, { path: "pubspec.yaml", sha256 }] }, null, 2) + "\n");
  const cited = async (name) => JSON.parse(await readFile(path.join(directory, name), "utf8")).evidence[1].sha256;
  const pubspec = "name: fixture\nversion: 1.0.3+61\n";
  git("init", "-q"); git("config", "user.name", "Release test"); git("config", "user.email", "release-test@example.invalid");
  await mkdir(directory, { recursive: true });
  await writeFile(path.join(repoDir, "pubspec.yaml"), pubspec);
  await cite("version-1.0.3.json", hash(pubspec));
  git("add", "-A"); git("commit", "-qm", "Published source"); const published = git("rev-parse", "HEAD");
  await cite("new-asset.json", hash(pubspec));
  await cite("unreviewed.json", hash("other content"));
  git("add", "-A"); git("commit", "-qm", "New source");
  await cite("not-committed.json", hash(pubspec));
  await writeFile(path.join(directory, "note-beside-a-record.md"), "# Una nota, no un registro\n");
  await prepareReleaseVersion({ repoDir, write: true, readDesktopPublication: async () => ({ version: "1.0.3", commit: published }),
    readAndroidPublication: async () => ({ version_name: "1.0.3", build_number: 78, commit: published }) });
  const advanced = hash(await readFile(path.join(repoDir, "pubspec.yaml"), "utf8"));
  assert.notEqual(advanced, hash(pubspec));
  assert.equal(await cited("new-asset.json"), advanced);
  assert.equal(await cited("not-committed.json"), advanced);
  assert.equal(await cited("version-1.0.3.json"), hash(pubspec), "a published record never changes");
  assert.equal(await cited("unreviewed.json"), hash("other content"), "a hash of other content still needs a person");
});

test("the records that no version carries yet decide the number, and each says what it is", async (t) => {
  const repoDir = await mkdtemp(path.join(os.tmpdir(), "release-version-kind-"));
  t.after(() => rm(repoDir, { recursive: true, force: true }));
  const git = (...args) => execFileSync("git", args, { cwd: repoDir, encoding: "utf8" }).trim();
  const directory = path.join(repoDir, "docs/releases/changes");
  const record = (id, rest) => writeFile(path.join(directory, `${id}.json`), JSON.stringify({ id, scope: "release", ...rest }) + "\n");
  git("init", "-q"); git("config", "user.name", "Release test"); git("config", "user.email", "release-test@example.invalid");
  await mkdir(directory, { recursive: true });
  await writeFile(path.join(repoDir, "pubspec.yaml"), "name: fixture\nversion: 1.0.155+61\n");
  await record("a-function-already-out", { kind: "feature" });
  await record("from-before-the-rule", {});
  git("add", "-A"); git("commit", "-qm", "Published source"); const published = git("rev-parse", "HEAD");
  const options = { repoDir, readDesktopPublication: async () => ({ version: "1.0.155", commit: published }),
    readAndroidPublication: async () => ({ version_name: "1.0.155", build_number: 78, commit: published }) };
  await record("a-fix", { kind: "fix" });
  await record("tools", { scope: "internal" });
  assert.equal((await prepareReleaseVersion(options)).version, "1.0.156");
  await record("not-said", {});
  await assert.rejects(prepareReleaseVersion(options), /"feature" or "fix": not-said\./u);
  assert.equal((await prepareReleaseVersion({ ...options, desktop: "windows" })).version, "1.0.156");
  await record("not-said", { kind: "feature" });
  git("add", "-A"); git("commit", "-qm", "New function");
  assert.equal((await prepareReleaseVersion({ ...options, write: true })).version, "1.1.0");
  assert.equal(await readFile(path.join(repoDir, "pubspec.yaml"), "utf8"), "name: fixture\nversion: 1.1.0+61\n");
  assert.equal(JSON.parse(await readFile(path.join(directory, "version-1.1.0.json"), "utf8")).id, "version-1-1-0");
});

test("a named branch reads the plan from a detached worktree and never writes", async (t) => {
  const repoDir = await mkdtemp(path.join(os.tmpdir(), "release-version-branch-"));
  t.after(() => rm(repoDir, { recursive: true, force: true }));
  const git = (...args) => execFileSync("git", args, { cwd: repoDir, encoding: "utf8" }).trim();
  git("init", "-q"); git("config", "user.name", "Release test"); git("config", "user.email", "release-test@example.invalid");
  await writeFile(path.join(repoDir, "pubspec.yaml"), "name: fixture\nversion: 1.0.3+61\n");
  git("add", "-A"); git("commit", "-qm", "Published source"); const published = git("rev-parse", "HEAD");
  await writeFile(path.join(repoDir, "new.txt"), "Pushed change\n");
  git("add", "-A"); git("commit", "-qm", "Pushed change"); git("switch", "-q", "--detach", "HEAD");
  let branchRead;
  const options = { repoDir, readDesktopPublication: async () => ({ version: "1.0.3", commit: published }),
    readAndroidPublication: async ({ branch }) => { branchRead = branch; return { version_name: "1.0.3", build_number: 78, commit: published }; } };
  await prepareReleaseVersion(options);
  assert.equal(branchRead, "", "detached, the checked-out branch is empty: the real reader refuses it");
  assert.equal((await prepareReleaseVersion({ ...options, branch: "main" })).notes_base, published);
  assert.equal(branchRead, "main");
  await assert.rejects(prepareReleaseVersion({ ...options, branch: "main", write: true }), /only reads/u);
  await assert.rejects(prepareReleaseVersion({ ...options, branch: "" }), /valid release branch/u);
  assert.equal(await readFile(path.join(repoDir, "pubspec.yaml"), "utf8"), "name: fixture\nversion: 1.0.3+61\n");
});
