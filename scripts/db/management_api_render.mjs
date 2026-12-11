#!/usr/bin/env node
// Prints the answer of the Supabase Management API SQL endpoint the way
// psql would have printed it, so callers of query.sh read the same output on
// the Mac (psql) and in a cloud session (Management API). See db_transport in
// scripts/db/lib.sh.
//
//   node management_api_render.mjs <answer.json> <table|csv|json>
//
// table and csv receive the rows of the last statement ([{column: value}]).
// json receives the single row that query.sh asked for,
// [{"rows": <jsonb_agg of the statement>}], and prints that array.

import { readFileSync } from "node:fs";

const [answerPath, format] = process.argv.slice(2);
const answer = JSON.parse(readFileSync(answerPath, "utf8"));
const rows = Array.isArray(answer) ? answer : [];

function cell(value) {
  if (value === null || value === undefined) return "";
  if (typeof value === "boolean") return value ? "t" : "f";
  if (typeof value === "object") return JSON.stringify(value);
  return String(value);
}

function columnsOf(list) {
  const seen = [];
  for (const row of list) {
    for (const key of Object.keys(row ?? {})) {
      if (!seen.includes(key)) seen.push(key);
    }
  }
  return seen;
}

if (format === "json") {
  const inner = rows[0]?.rows ?? [];
  process.stdout.write(`${JSON.stringify(inner, null, 4)}\n`);
} else if (format === "csv") {
  const columns = columnsOf(rows);
  const quote = (text) => (/[",\r\n]/.test(text) ? `"${text.replaceAll('"', '""')}"` : text);
  if (columns.length) {
    process.stdout.write(`${columns.map(quote).join(",")}\n`);
    for (const row of rows) {
      process.stdout.write(`${columns.map((column) => quote(cell(row[column]))).join(",")}\n`);
    }
  }
} else if (format === "table") {
  const columns = columnsOf(rows);
  if (columns.length) {
    const lines = rows.map((row) => columns.map((column) => cell(row[column]).replaceAll("\n", "\\n")));
    const widths = columns.map((column, index) =>
      Math.max(column.length, ...lines.map((line) => line[index].length)));
    const pad = (text, width) => text + " ".repeat(Math.max(0, width - text.length));
    process.stdout.write(` ${columns.map((column, index) => pad(column, widths[index])).join(" | ")}\n`);
    process.stdout.write(`${widths.map((width) => "-".repeat(width + 2)).join("+")}\n`);
    for (const line of lines) {
      process.stdout.write(` ${line.map((text, index) => pad(text, widths[index])).join(" | ")}\n`);
    }
  }
  process.stdout.write(`(${rows.length} ${rows.length === 1 ? "row" : "rows"})\n`);
} else {
  console.error("Usage: management_api_render.mjs <answer.json> <table|csv|json>");
  process.exit(64);
}
