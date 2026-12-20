// Run with deno test --node-modules-dir=false tool/bank_engine/benchmark_test.ts
import { cpuUsage } from "node:process";
import { decide } from "../../supabase/functions/bank-autopilot/bank_engine.js";

function fixture(deposits: number) {
  const direct = 40 - deposits;
  const rows = Array.from({ length: 40 }, (_, i) => {
    const card = i >= direct;
    const text = card ? "Abono tarjetas" : "Transferencia a Proveedor Norte";
    return {
      id: `row-${i}`,
      file_sha256: "a".repeat(64),
      source_row_id: `line-${i}`,
      ordinal: i + 1,
      amount: card ? 79000 + i * 1450 : 30000 + i * 5000,
      booking_date: "2026-05-08",
      direction: card ? "credit" : "debit",
      description: text,
      normalized_description: text.toLowerCase(),
      counterparty_observed: card ? null : "Proveedor Norte",
    };
  });
  const candidates = Array.from({ length: 600 }, (_, i) => {
    const sale = deposits > 0 && i >= direct + (direct > 0 ? 80 : 0);
    return {
      target_id: `candidate-${i}`,
      target_kind: sale ? "sales_payment" : "purchase_payment",
      direction: sale ? "credit" : "debit",
      amount: i < direct
        ? rows[i].amount
        : sale
        ? 5000 + (i % 25) * 500
        : 30500 + i * 5000,
      counterparty: sale ? null : "Proveedor Norte",
      label: `Documento ${i}`,
      occurred_on: sale ? "2026-05-07" : "2026-05-08",
      ...(sale
        ? {
          provider: "transbank",
          instrument: "debit",
          payment_method_code: "card_debit",
        }
        : {}),
    };
  });
  return JSON.stringify({
    rows,
    catalog: { candidates },
    erp_account_id: "bank",
    terminals: [{
      profile_id: "term",
      provider_code: "transbank",
      provider_name: "Terminal",
      terminal_name: "Principal",
      descriptor_patterns: ["abono tarjetas"],
      payment_method_code: "card_debit",
      instrument: "debit",
      effective_from: "2026-01-01",
      clearing_since: "2026-04-01",
      clearing_account_id: "bridge",
    }],
    clearing: [{
      account_id: "bridge",
      on: "2026-05-07",
      debit: 3000000,
      credit: 0,
    }],
  });
}

for (const deposits of [20, 40, 0]) {
  Deno.test(`decide · 40 filas (${deposits} abonos) y 600 operaciones`, () => {
    const input = fixture(deposits);
    let first = "";
    const samples: number[] = [];
    for (let pass = 0; pass < 6; pass++) {
      const start = cpuUsage();
      const output = decide(input);
      const elapsed = cpuUsage(start);
      samples.push((elapsed.user + elapsed.system) / 1000);
      if (pass === 0) first = output;
      if (output !== first) throw new Error("unstable_result");
    }
    const { decisions, questions } = JSON.parse(first);
    if (
      decisions.length + questions.length !== 40 ||
      decisions.filter((d: { kind: string }) => d.kind === "operation")
          .length !== 40 - deposits ||
      decisions.filter((d: { kind: string }) => d.kind === "cardDeposit")
              .length === 0 && deposits > 0
    ) {
      throw new Error("incomplete_result");
    }
    const hot = samples.slice(1).sort((a, b) => a - b);
    console.log(
      `CPU local en ms · primera ${samples[0].toFixed(2)} · mediana de cinco ${
        hot[2].toFixed(2)
      } · máxima ${
        Math.max(...samples).toFixed(2)
      } · ${decisions.length} cierres y ${questions.length} preguntas`,
    );
    if (Math.max(...samples) >= 2000) throw new Error("cpu_budget_exceeded");
  });
}
