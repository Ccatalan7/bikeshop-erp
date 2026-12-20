// El boleto de un uso identifica un trabajo de la base. Las decisiones las
// toma el Dart compilado en scripts/dev/build_bank_engine.sh.
import { serve } from "https://deno.land/std@0.168.0/http/server.ts";
import { createClient } from "https://esm.sh/@supabase/supabase-js@2";
import { decodeBase64Url } from "../_shared/mail_sync_parse.ts";
import { downloadMailAttachment } from "../_shared/mail_attachment.ts";
import { decide, engineVersion, readStatement } from "./bank_engine.js";
import { readStatementPdf } from "./statement_pdf.ts";
import { dispatchBankAutopilot } from "./worker.ts";

const url = Deno.env.get("SUPABASE_URL");
const serviceKey = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY");
const runtime =
  (globalThis as { EdgeRuntime?: { waitUntil(work: Promise<unknown>): void } }).EdgeRuntime;

serve(async (req) => {
  if (!url || !serviceKey) {
    return Response.json({ ok: false, error: "server_not_configured" }, { status: 503 });
  }
  const client = createClient(url, serviceKey, {
    auth: { autoRefreshToken: false, persistSession: false },
  });
  return await dispatchBankAutopilot(req, {
    rpc: (fn, args) => client.rpc(fn, args),
    download: async (tenantId, messageId, attachmentId) => {
      const file = await downloadMailAttachment(client, tenantId, messageId, attachmentId, {
        persistRefresh: false,
      });
      return decodeBase64Url(file.data_base64);
    },
    read: (bytes, messageId, rut) => readStatementPdf(bytes, messageId, rut, readStatement),
    decide,
    engineVersion,
  }, runtime?.waitUntil.bind(runtime));
});
