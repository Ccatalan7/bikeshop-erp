// Sólo la prueba de paridad inicia este programa local con datos inventados.
// La ejecución de Edge no dispone de Worker.
Reflect.deleteProperty(globalThis, "Worker");
const { readStatementPdf } = await import("./statement_pdf.ts");
const { readStatement } = await import("./bank_engine.js");
const fixture = await new Response(Deno.stdin.readable).json();
const bytes = Uint8Array.from(atob(fixture.bytes), (c) => c.charCodeAt(0));
const reading = await readStatementPdf(bytes, "correo", fixture.company, readStatement);
await Deno.stdout.write(new TextEncoder().encode(JSON.stringify(reading)));
