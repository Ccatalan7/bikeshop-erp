// La factura electrónica que un proveedor manda por correo (20261229000000).
// Aquí sólo se baja y se pasa a texto: la lee la base
// (`tax_documents_read_internal`), y nadie la registra sin mirarla.

const MAX_CHARS = 4_000_000;

/** El archivo como texto. Dice en su primera línea con qué letras viene, casi
 * siempre ISO-8859-1; si no lo dice y no es UTF-8, también lo es. */
export function taxFileText(base64: string): string {
  const binary = atob(base64);
  const bytes = new Uint8Array(binary.length);
  for (let i = 0; i < binary.length; i++) bytes[i] = binary.charCodeAt(i);
  const head = binary.slice(0, 300);
  const said = /<\?xml[^>]*encoding\s*=\s*["']([A-Za-z0-9._-]{3,20})["']/u.exec(head)?.[1];
  let text = decode(bytes, said ?? "utf-8");
  if (text === null || (!said && text.includes("\uFFFD"))) text = decode(bytes, "iso-8859-1") ?? "";
  // Postgres no guarda el carácter nulo.
  text = text.replaceAll("\u0000", "").replace(/^\uFEFF/u, "").trim();
  if (text.length > MAX_CHARS) throw new Error("El archivo es demasiado grande");
  return text;
}

function decode(bytes: Uint8Array, label: string): string | null {
  try {
    return new TextDecoder(label).decode(bytes);
  } catch {
    return null;
  }
}

type Claimed = { tenant_id: string; message_id: string; part: string };
type Dependencies = {
  claim(): Promise<Claimed | null>;
  download(file: Claimed): Promise<{ data_base64: string }>;
  save(file: Claimed, xml: string | null, error: string | null): Promise<void>;
  /** Queda tiempo para otra. */
  goesOn(): boolean;
};

/** Baja las que falten, de a una. Una que no se pudo bajar queda anotada y se
 * intenta después: no detiene a las demás. */
export async function readTaxFiles(deps: Dependencies): Promise<number> {
  let read = 0;
  for (let i = 0; i < 20 && deps.goesOn(); i++) {
    const file = await deps.claim();
    if (!file) break;
    let xml: string | null = null;
    let failure: string | null = null;
    try {
      xml = taxFileText((await deps.download(file)).data_base64);
    } catch (error) {
      failure = error instanceof Error ? error.message : "No se pudo bajar";
    }
    await deps.save(file, xml || null, failure);
    if (xml) read++;
  }
  return read;
}
