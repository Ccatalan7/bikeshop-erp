// Copies a product photo saved with another server's address into
// `vinabike-assets` (20261205084500_product_photos_live_with_us.sql). Started
// by the database when a product is saved with a foreign photo, and by nobody
// else: see `runProductPhotoCopy`.
import { serve } from "https://deno.land/std@0.168.0/http/server.ts";
import { createClient } from "https://esm.sh/@supabase/supabase-js@2";
import {
  AlphaAction,
  ImageMagick,
  initializeImageMagick,
  MagickColors,
  MagickFormat,
  MagickGeometry,
  MagickReadSettings,
} from "npm:@imagemagick/magick-wasm@0.0.35";
import {
  MAX_REQUEST_BYTES,
  type PhotoCopyClient,
  runProductPhotoCopy,
} from "../_shared/product_photo_copy.ts";

const SUPABASE_URL = Deno.env.get("SUPABASE_URL") ?? "";
const SUPABASE_SERVICE_ROLE_KEY = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY") ?? "";

// The ERP's own uploads: JPEG at quality 80, at most 1200 px.
const MAX_LONG_EDGE = 1200;
const QUALITY = 80;

const wasmBytes = await Deno.readFile(
  new URL(
    "magick.wasm",
    import.meta.resolve("npm:@imagemagick/magick-wasm@0.0.35"),
  ),
);
await initializeImageMagick(wasmBytes);

function optimizeForLists(bytes: Uint8Array): Uint8Array {
  // A JPEG is decoded at the smallest scale that still covers the target, not
  // at full size: a 17-megapixel photo took 1.4 s of CPU and takes 0.24
  // (2026-12-14). At full size the runtime cut the function before it could
  // say how it ended. Other formats ignore the hint.
  const settings = new MagickReadSettings();
  settings.setDefine(MagickFormat.Jpeg, "size", `${MAX_LONG_EDGE}x${MAX_LONG_EDGE}`);
  return ImageMagick.read(bytes, settings, (image) => {
    image.autoOrient();
    if (image.width > MAX_LONG_EDGE || image.height > MAX_LONG_EDGE) {
      const geometry = new MagickGeometry(MAX_LONG_EDGE, MAX_LONG_EDGE);
      geometry.greater = true;
      image.resize(geometry);
    }
    // JPEG has no transparency: a cut-out goes on white, not on black.
    image.backgroundColor = MagickColors.White;
    image.alpha(AlphaAction.Remove);
    image.strip();
    image.quality = QUALITY;
    return image.write(MagickFormat.Jpeg, (data) => Uint8Array.from(data));
  });
}

function jsonResponse(body: unknown, status = 200) {
  return new Response(JSON.stringify(body), {
    status,
    headers: { "Content-Type": "application/json" },
  });
}

serve(async (request) => {
  if (request.method !== "POST") {
    return jsonResponse({ ok: false, error: "method_not_allowed" }, 405);
  }
  const raw = await request.text();
  let payload: unknown = null;
  if (raw.length <= MAX_REQUEST_BYTES) {
    try {
      payload = JSON.parse(raw);
    } catch (_) {
      payload = null;
    }
  }
  if (!SUPABASE_URL || !SUPABASE_SERVICE_ROLE_KEY) {
    console.error("[PRODUCT-PHOTO-COPY] Required server configuration is absent");
    return jsonResponse({ ok: false, error: "server_not_configured" }, 503);
  }
  const client = createClient(SUPABASE_URL, SUPABASE_SERVICE_ROLE_KEY, {
    auth: { autoRefreshToken: false, persistSession: false },
  });
  const answer = await runProductPhotoCopy({
    client: client as unknown as PhotoCopyClient,
    payload,
    fetchFn: (url, init) => fetch(url, init),
    optimize: optimizeForLists,
  });
  // Sizes and codes only: never the address of the photo.
  console.log("[PRODUCT-PHOTO-COPY]", answer.status, JSON.stringify(answer.body));
  return jsonResponse(answer.body, answer.status);
});
