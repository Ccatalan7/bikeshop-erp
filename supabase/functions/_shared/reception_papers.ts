// El PDF de recepción que se le mandó al cliente se guarda tal como salió, en
// el almacenamiento privado, con su huella (20261224020000). El dibujo puede
// cambiar con los años; el que él aceptó tiene que poder abrirse igual.

import type { WorkshopNoticeDocument } from "./workshop_notice_document.ts";

export const customerPapersBucket = "customer-papers";

interface PaperStore {
  storage: {
    from(bucket: string): {
      upload(
        path: string,
        body: Uint8Array,
        options: { contentType: string; upsert: boolean },
      ): Promise<{ error: { message: string } | null }>;
    };
  };
  rpc(
    name: string,
    params: Record<string, unknown>,
  ): PromiseLike<{ data: unknown; error: { message: string } | null }>;
}

export async function sha256Hex(bytes: Uint8Array): Promise<string> {
  const digest = await crypto.subtle.digest("SHA-256", bytes.slice().buffer as ArrayBuffer);
  return [...new Uint8Array(digest)].map((byte) => byte.toString(16).padStart(2, "0")).join("");
}

/// Falso cuando el documento no es una recepción. Una falla se lanza: quien
/// llama la anota, porque el mensaje ya salió.
export async function keepReceptionPaper(params: {
  store: PaperStore;
  tenantId: string;
  document: WorkshopNoticeDocument;
}): Promise<boolean> {
  const { store, tenantId, document } = params;
  if (!document.reception) return false;
  const { documentId, accepted } = document.reception;
  const sha256 = await sha256Hex(document.bytes);
  const path = `${tenantId}/recepcion/${documentId}/${sha256.slice(0, 16)}${
    accepted ? "-aceptada" : ""
  }.pdf`;
  const { error } = await store.storage.from(customerPapersBucket).upload(path, document.bytes, {
    contentType: "application/pdf",
    upsert: false,
  });
  if (error) throw new Error(`reception_paper_not_stored: ${error.message}`);
  const kept = await store.rpc("job_reception_file_kept_v1", {
    p_tenant_id: tenantId,
    p_document_id: documentId,
    p_accepted: accepted,
    p_storage_path: path,
    p_sha256: sha256,
    p_size_bytes: document.bytes.byteLength,
  });
  if (kept.error) throw new Error(`reception_paper_not_registered: ${kept.error.message}`);
  return true;
}
