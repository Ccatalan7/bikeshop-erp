import assert from "node:assert/strict";
import { readFile, readdir } from "node:fs/promises";
import path from "node:path";
import test from "node:test";
import { fileURLToPath } from "node:url";

const root = path.resolve(path.dirname(fileURLToPath(import.meta.url)), "../..");
const workflowsDir = path.join(root, ".github/workflows");
const read = (relative) => readFile(path.join(root, relative), "utf8");

test("every push to main is checked, without a paths filter", async () => {
  const workflow = await read(".github/workflows/release-records.yml");
  const trigger = workflow.slice(workflow.indexOf("\non:"), workflow.indexOf("\npermissions:"));
  assert.match(trigger, /\n  push:\n    branches:\n      - main\n/u);
  assert.doesNotMatch(trigger, /paths/u);
  assert.match(workflow, /\n  contents: read\n/u);
  assert.match(workflow, /\n  actions: read\n/u, "the Android notes base is read from its run");
  assert.match(workflow, /run: bash scripts\/releases\/check_release_records_on_main\.sh/u);
});

test("it warns and never gates a deploy", async () => {
  const others = (await readdir(workflowsDir))
    .filter((name) => name.endsWith(".yml") && name !== "release-records.yml");
  for (const name of others) {
    const text = await readFile(path.join(workflowsDir, name), "utf8");
    assert.doesNotMatch(text, /release-records|check_release_records_on_main/u, name);
  }
});

test("it runs the preparation's checks from the publishers' base, read-only", async () => {
  const script = await read("scripts/releases/check_release_records_on_main.sh");
  assert.match(script, /release_version\.mjs --prepare --macos --branch=main\)/u, "main, also from a detached worktree");
  assert.doesNotMatch(script, /--write/u, "the check never bumps the version");
  assert.match(script, /--check-index --from-commit "\$notes_base"/u);
  assert.match(script, /for platform in macos android; do/u);
  assert.match(script, /--from-commit "\$notes_base" --to-commit "\$head_sha"/u);
  // The exit that asks for nothing comes before the review, and preparation has none.
  assert.ok(script.indexOf("rangeShipsInAnApp") > 0 && script.indexOf("rangeShipsInAnApp") < script.indexOf("--check-index"));
  const prepare = await read("scripts/releases/prepare_erp_update.sh");
  assert.doesNotMatch(prepare, /rangeShipsInAnApp/u, "a version still needs a reviewed change");
  assert.match(prepare, /for platform in macos android; do/u, "the same targets preparation assembles");
});
