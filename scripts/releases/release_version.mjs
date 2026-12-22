#!/usr/bin/env node
import { execFileSync } from "node:child_process";
import { createHash } from "node:crypto";
import { mkdir, readFile, writeFile } from "node:fs/promises";
import path from "node:path";
import { fileURLToPath } from "node:url";
import { resolveLatestAndroidPublicationManifest } from "./resolve_paired_release_notes_base.mjs";

const REPO = "Ccatalan7/bikeshop-erp";
const VERSION = /^(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)$/u;
const COMMIT = /^[a-f0-9]{40}$/u;

export function compareVersions(a, b) {
  if (!VERSION.test(a ?? "") || !VERSION.test(b ?? "")) throw new Error("Release versions must be major.minor.patch.");
  const left = a.split(".").map(Number);
  const right = b.split(".").map(Number);
  if (![...left, ...right].every(Number.isSafeInteger)) throw new Error("Release version numbers are too large.");
  for (let i = 0; i < 3; i++) if (left[i] !== right[i]) return left[i] > right[i] ? 1 : -1;
  return 0;
}

export function assertForwardReleaseVersion({ version, publishedVersion, commit, publishedCommit }) {
  const comparison = compareVersions(version, publishedVersion);
  if (!COMMIT.test(commit ?? "") || !COMMIT.test(publishedCommit ?? "")) throw new Error("Release version checks require exact source commits.");
  if (comparison < 0 || (comparison === 0 && commit !== publishedCommit)) {
    throw new Error(`Version ${version} is already published. Prepare a new visible version after ${publishedVersion}.`);
  }
}

/**
 * The number people see, as every app numbers its versions (owner, 2026-12-22:
 * «publica como publican todos los developers»; it had reached 1.0.155). A new
 * function moves the second number and starts the third over; a release with only
 * fixes moves the third. The first one is moved by hand in pubspec.yaml, for a
 * change that is a new stage of the product.
 */
export function planReleaseVersion({ currentVersion, publications, headCommit, dirty, feature = false }) {
  if (!COMMIT.test(headCommit ?? "") || !Array.isArray(publications) || !publications.length) throw new Error("Verified publication history is required.");
  const ordered = [...publications].sort((a, b) => compareVersions(b.version, a.version));
  for (const publication of ordered) {
    if (!COMMIT.test(publication.commit ?? "")) throw new Error("A publication has invalid source evidence.");
  }
  const published = ordered[0].version;
  const comparison = compareVersions(currentVersion, published);
  if (comparison < 0) throw new Error("The source version is behind the published version; recover the current source first.");
  const retry = !dirty && ordered.some((p) => p.commit === headCommit && p.version === currentVersion);
  if (comparison > 0 || retry) return { version: currentVersion, retry, changed: false };
  const [major, minor, patch] = published.split(".").map(Number);
  const next = feature ? [major, minor + 1, 0] : [major, minor, patch + 1];
  if (!next.every(Number.isSafeInteger)) throw new Error("The next version is outside its number boundary.");
  return { version: next.join("."), retry: false, changed: true };
}

const CHANGES = "docs/releases/changes";

/** The change records that no version carries yet, by their path. */
async function unpublishedRecords(repoDir, notesBase) {
  const names = [["diff", "--name-only", "--diff-filter=A", notesBase], ["ls-files", "--others", "--exclude-standard"]]
    .flatMap((args) => command(repoDir, "git", [...args, "--", CHANGES]).split("\n"))
    // Beside the records there can be a note in Markdown: on 2026-12-21 one
    // stopped the preparation after the whole suite had passed.
    .filter((name) => name.endsWith(".json"));
  return Promise.all(names.map(async (name) => {
    const file = path.join(repoDir, name);
    const text = await readFile(file, "utf8");
    return { file, text, record: JSON.parse(text) };
  }));
}

function sha256(text) {
  return createHash("sha256").update(text).digest("hex");
}

function command(repoDir, bin, args) {
  return execFileSync(bin, args, { cwd: repoDir, encoding: "utf8", maxBuffer: 8 * 1024 * 1024 }).trim();
}

export function desktopPublicationFromManifest(manifest, desktop) {
  const version = desktop === "macos" ? manifest.short_version :
    /^Vinabike ERP Windows ([0-9]+\.[0-9]+\.[0-9]+)(?:\+[0-9]+)?$/u.exec(manifest.release_name ?? "")?.[1];
  compareVersions(version, version);
  if (!COMMIT.test(manifest.commit ?? "")) throw new Error("The desktop publication has invalid source evidence.");
  return { version, commit: manifest.commit };
}

async function desktopPublication(repoDir, desktop) {
  const manifestName = `${desktop}-release-manifest.json`;
  let tag = "macos-latest";
  if (desktop === "windows") {
    // Windows uses immutable release tags; it has no windows-latest alias.
    const pages = JSON.parse(command(repoDir, "gh", ["api", "--paginate", "--slurp", `repos/${REPO}/releases?per_page=100`]));
    const release = pages.flat().filter((r) => !r.draft && !r.prerelease && r.tag_name.startsWith("windows-v") &&
      r.assets?.some((asset) => asset.name === manifestName)).sort((a, b) => b.published_at.localeCompare(a.published_at))[0];
    if (!release) throw new Error("No verified Windows publication is available.");
    tag = release.tag_name;
  }
  // REST only: `gh release download` also asks GitHub's GraphQL API, which
  // a cloud session of Claude Code cannot reach (2026-12-12).
  const release = JSON.parse(command(repoDir, "gh", ["api", `repos/${REPO}/releases/tags/${tag}`]));
  const asset = (release.assets ?? []).find((candidate) => candidate.name === manifestName);
  if (!asset) throw new Error(`Release ${tag} has no ${manifestName}.`);
  const text = command(repoDir, "gh", ["api", "-H", "Accept: application/octet-stream", `repos/${REPO}/releases/assets/${asset.id}`]);
  const manifest = JSON.parse(text);
  if (desktop === "windows" && (manifest.tag_name !== tag || manifest.publish_requested !== true)) throw new Error("The Windows manifest does not identify a published release.");
  return desktopPublicationFromManifest(manifest, desktop);
}

// `branch` names the release branch for a read-only plan: a check of what a push
// to main ships runs from a detached worktree too (check_release_records_on_main.sh).
// Writing the next version always reads the branch that is checked out.
export async function prepareReleaseVersion({ repoDir = process.cwd(), desktop = "macos", write = false, branch: namedBranch,
  readDesktopPublication = desktopPublication, readAndroidPublication = resolveLatestAndroidPublicationManifest } = {}) {
  if (!["macos", "windows"].includes(desktop)) throw new Error("Select a supported desktop release channel.");
  if (namedBranch !== undefined && write) throw new Error("A named branch only reads the release plan; --write uses the checked-out branch.");
  if (namedBranch !== undefined && !/^[A-Za-z0-9._-]+(?:\/[A-Za-z0-9._-]+)*$/u.test(namedBranch)) throw new Error("Name a valid release branch.");
  const head = command(repoDir, "git", ["rev-parse", "HEAD"]);
  const branch = namedBranch ?? command(repoDir, "git", ["branch", "--show-current"]);
  const desktopRelease = await readDesktopPublication(repoDir, desktop);
  const android = await readAndroidPublication({ repositoryRoot: repoDir, branch, headSha: head });
  const publications = [desktopRelease, { version: android.version_name, commit: android.commit }];
  for (const publication of publications) command(repoDir, "git", ["merge-base", "--is-ancestor", publication.commit, head]);
  const notesBase = command(repoDir, "git", ["merge-base", desktopRelease.commit, android.commit]);
  const file = path.join(repoDir, "pubspec.yaml");
  const content = await readFile(file, "utf8");
  const match = /^version:[ \t]*([^+\s]+)(\+[1-9][0-9]*)?[ \t]*$/mu.exec(content);
  if (!match) throw new Error("pubspec.yaml has no valid release version.");
  const dirty = Boolean(command(repoDir, "git", ["status", "--porcelain"]));
  const unpublished = await unpublishedRecords(repoDir, notesBase);
  const changes = unpublished.map(({ record }) => record).filter((record) => record.scope === "release");
  const untold = changes.filter((record) => record.kind === undefined).map((record) => record.id);
  // Windows can lag behind and still carry records from before they said it.
  if (desktop === "macos" && untold.length) {
    throw new Error(`Each release change says what it is, "kind": "feature" or "fix": ${untold.join(", ")}.`);
  }
  const plan = planReleaseVersion({ currentVersion: match[1], publications, headCommit: head, dirty,
    feature: changes.some((record) => record.kind === "feature") });
  if (write && plan.changed) {
    const next = content.slice(0, match.index) + `version: ${plan.version}${match[2] ?? "+1"}` + content.slice(match.index + match[0].length);
    // The automatic version change is metadata, not an invented user benefit.
    const directory = path.join(repoDir, CHANGES);
    await mkdir(directory, { recursive: true });
    const recordPath = path.join(directory, `version-${plan.version}.json`);
    try {
      await readFile(recordPath);
      throw new Error("A record already exists for the next version; review it before publication.");
    } catch (error) {
      if (error.code !== "ENOENT") throw error;
    }
    // An unpublished record that cites pubspec.yaml reviewed everything but the
    // line changed here: left alone its hash goes stale and the preparation
    // stops (2026-12-12 and 2026-12-20). Only the hash of the exact content
    // being replaced moves forward; any other one still needs a person.
    for (const { file: citing, text, record } of unpublished) {
      const cited = record.evidence?.find((item) => item.path === "pubspec.yaml");
      if (cited?.sha256 === sha256(content)) await writeFile(citing, text.replace(cited.sha256, sha256(next)));
    }
    await writeFile(recordPath, JSON.stringify({
      schema_version: 1, id: `version-${plan.version.replaceAll(".", "-")}`, source: "ai", scope: "internal",
      platforms: ["macos", "windows", "android", "web", "ios"], module: "general",
      title: "", summary: "", items: [],
      evidence: [{ path: "pubspec.yaml", sha256: sha256(next) }],
    }, null, 2) + "\n", { flag: "wx" });
    await writeFile(file, next);
  }
  return { ...plan, notes_base: notesBase, publications };
}

async function main() {
  const args = process.argv.slice(2);
  if (args[0] === "--check-desktop") {
    const [desktop, version, commit] = args.slice(1);
    if (!["macos", "windows"].includes(desktop) || args.length !== 4) throw new Error("Select an exact desktop publication to check.");
    const published = await desktopPublication(process.cwd(), desktop);
    assertForwardReleaseVersion({ version, publishedVersion: published.version, commit, publishedCommit: published.commit });
    return;
  }
  if (args[0] === "--assert-forward") {
    if (args.length !== 5) throw new Error("Select exact published and new release versions and commits.");
    const [version, publishedVersion, commit, publishedCommit] = args.slice(1);
    assertForwardReleaseVersion({ version, publishedVersion, commit, publishedCommit });
    return;
  }
  const branchArg = args.find((arg) => arg.startsWith("--branch="));
  const flags = args.filter((arg) => arg !== branchArg);
  if (!flags.includes("--prepare") || flags.some((arg) => !["--prepare", "--write", "--macos", "--windows"].includes(arg))) throw new Error("Use --prepare [--write | --branch=<name>] [--macos|--windows] or --assert-forward version publishedVersion commit publishedCommit.");
  console.log(JSON.stringify(await prepareReleaseVersion({ desktop: flags.includes("--windows") ? "windows" : "macos", write: flags.includes("--write"),
    branch: branchArg?.slice("--branch=".length) })));
}

if (process.argv[1] && path.resolve(process.argv[1]) === fileURLToPath(import.meta.url)) {
  main().catch((error) => { console.error(`Release version preparation failed: ${error.message}`); process.exitCode = 1; });
}
