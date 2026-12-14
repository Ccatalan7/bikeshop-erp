// Copies a product photo that was saved with another server's address into
// `vinabike-assets`, so the customer never loads it from there (see
// 20261205084500_product_photos_live_with_us.sql). The database starts it
// when a product is saved with a foreign photo, posting a single-use ticket;
// the photo to copy comes from redeeming that ticket, never from the request.

export const PHOTO_BUCKET = "vinabike-assets";
export const MAX_PHOTO_BYTES = 8 * 1024 * 1024;
const MAX_REDIRECTS = 3;
const FETCH_TIMEOUT_MS = 20_000;
// A ticket is a job id and 64 hex characters.
export const MAX_REQUEST_BYTES = 512;
// Cut twice while shrinking the photo (the runtime ends the function without
// telling it): from the third try the original serves both, so no photo keeps
// another server's address because it is too heavy to shrink.
export const ORIGINAL_ONLY_FROM_ATTEMPT = 3;

export type PhotoFetch = (url: string, init?: RequestInit) => Promise<Response>;

/** Re-encodes a photo for the lists and the store (JPEG, long edge ≤ 1200). */
export type PhotoOptimizer = (bytes: Uint8Array) => Uint8Array | null;

export interface PhotoCopyClient {
  rpc(
    fn: string,
    args: Record<string, unknown>,
  ): PromiseLike<{ data: unknown; error: unknown }>;
  storage: {
    from(bucket: string): {
      upload(
        path: string,
        body: Uint8Array,
        options: { contentType: string; cacheControl: string; upsert: boolean },
      ): PromiseLike<{ error: unknown }>;
      getPublicUrl(path: string): { data: { publicUrl: string } };
    };
  };
}

export interface PhotoCopyAnswer {
  status: number;
  body: Record<string, unknown>;
}

interface Ticket {
  jobId: string;
  token: string;
}

interface RedeemedJob {
  job_id: string;
  tenant_id: string;
  product_id: string;
  source_url: string;
  attempts: number;
}

interface PhotoType {
  contentType: string;
  extension: string;
}

const UUID = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/;

export function parseTicket(payload: unknown): Ticket | null {
  if (!payload || typeof payload !== "object" || Array.isArray(payload)) {
    return null;
  }
  const record = payload as Record<string, unknown>;
  const jobId = typeof record.job_id === "string" ? record.job_id : "";
  const token = typeof record.token === "string" ? record.token : "";
  if (!UUID.test(jobId) || !/^[0-9a-f]{64}$/.test(token)) return null;
  return { jobId, token };
}

/**
 * The full-size photo first: a CDN thumbnail (`.jpg_220x220.jpg`,
 * `.jpg_640x640q90.jpg_.webp`) names its original by dropping the suffix,
 * the same rule as `canonicalProductImageIdentity` in the ERP. The address as
 * saved is the fallback.
 */
export function originalPhotoCandidates(sourceUrl: string): string[] {
  let url: URL;
  try {
    url = new URL(sourceUrl);
  } catch (_) {
    return [sourceUrl];
  }
  const original = url.pathname.replace(
    /(\.(?:jpe?g|png|webp|gif))_[^/]*$/i,
    "$1",
  );
  if (original === url.pathname) return [sourceUrl];
  const full = new URL(url.toString());
  full.pathname = original;
  return [full.toString(), sourceUrl];
}

/** Public web addresses only: no local names, IP literals, ports or users. */
export function isFetchablePhotoUrl(url: URL): boolean {
  if (url.protocol !== "https:" && url.protocol !== "http:") return false;
  if (url.username || url.password) return false;
  if (url.port && url.port !== "80" && url.port !== "443") return false;
  const host = url.hostname.toLowerCase();
  if (!host || !host.includes(".")) return false;
  if (
    host === "localhost" || host.endsWith(".localhost") ||
    host.endsWith(".local") || host.endsWith(".internal") ||
    host.endsWith(".arpa")
  ) {
    return false;
  }
  // IPv4 and IPv6 literals.
  if (/^[0-9.]+$/.test(host) || host.includes(":") || host.startsWith("[")) {
    return false;
  }
  return true;
}

/** What the bytes are, by their signature: raster photos only. */
export function sniffPhotoType(bytes: Uint8Array): PhotoType | null {
  if (bytes.length >= 3 && bytes[0] === 0xff && bytes[1] === 0xd8 && bytes[2] === 0xff) {
    return { contentType: "image/jpeg", extension: "jpg" };
  }
  if (
    bytes.length >= 8 && bytes[0] === 0x89 && bytes[1] === 0x50 &&
    bytes[2] === 0x4e && bytes[3] === 0x47
  ) {
    return { contentType: "image/png", extension: "png" };
  }
  if (bytes.length >= 6 && bytes[0] === 0x47 && bytes[1] === 0x49 && bytes[2] === 0x46) {
    return { contentType: "image/gif", extension: "gif" };
  }
  if (
    bytes.length >= 12 &&
    String.fromCharCode(bytes[0], bytes[1], bytes[2], bytes[3]) === "RIFF" &&
    String.fromCharCode(bytes[8], bytes[9], bytes[10], bytes[11]) === "WEBP"
  ) {
    return { contentType: "image/webp", extension: "webp" };
  }
  return null;
}

async function readBounded(response: Response): Promise<Uint8Array | null> {
  if (!response.body) return new Uint8Array(0);
  const reader = response.body.getReader();
  const chunks: Uint8Array[] = [];
  let total = 0;
  while (true) {
    const { done, value } = await reader.read();
    if (done) break;
    total += value.length;
    if (total > MAX_PHOTO_BYTES) {
      await reader.cancel();
      return null;
    }
    chunks.push(value);
  }
  const bytes = new Uint8Array(total);
  let offset = 0;
  for (const chunk of chunks) {
    bytes.set(chunk, offset);
    offset += chunk.length;
  }
  return bytes;
}

type Download = { bytes: Uint8Array; type: PhotoType } | { error: string };

// A CDN that negotiates the format answers any wildcard (`*/*`, `image/*`)
// with a WebP it re-encoded; without one, it sends the original JPEG (measured
// 2026-12-05: 1000 px, 266 KB against a 47 KB WebP). A server that refuses to
// negotiate (406) is asked again with the wildcard.
const ORIGINAL_FORMATS = "image/jpeg, image/png, image/gif";
const ANY_FORMAT = "image/webp, image/*;q=0.8, */*;q=0.5";

export async function downloadPhoto(
  fetchFn: PhotoFetch,
  startUrl: string,
): Promise<Download> {
  const original = await downloadPhotoAs(fetchFn, startUrl, ORIGINAL_FORMATS);
  if ("error" in original && original.error === "http_406") {
    return await downloadPhotoAs(fetchFn, startUrl, ANY_FORMAT);
  }
  return original;
}

async function downloadPhotoAs(
  fetchFn: PhotoFetch,
  startUrl: string,
  accept: string,
): Promise<Download> {
  let current = startUrl;
  for (let hop = 0; hop <= MAX_REDIRECTS; hop++) {
    let url: URL;
    try {
      url = new URL(current);
    } catch (_) {
      return { error: "bad_url" };
    }
    if (!isFetchablePhotoUrl(url)) return { error: "url_not_allowed" };
    let response: Response;
    try {
      response = await fetchFn(url.toString(), {
        redirect: "manual",
        signal: AbortSignal.timeout(FETCH_TIMEOUT_MS),
        headers: { Accept: accept },
      });
    } catch (_) {
      return { error: "unreachable" };
    }
    if (response.status >= 300 && response.status < 400) {
      const location = response.headers.get("location");
      await response.body?.cancel();
      if (!location) return { error: "redirect_without_location" };
      current = new URL(location, url).toString();
      continue;
    }
    if (!response.ok) {
      await response.body?.cancel();
      return { error: `http_${response.status}` };
    }
    const declared = Number(response.headers.get("content-length") ?? "0");
    if (declared > MAX_PHOTO_BYTES) {
      await response.body?.cancel();
      return { error: "too_large" };
    }
    const bytes = await readBounded(response);
    if (bytes === null) return { error: "too_large" };
    if (bytes.length === 0) return { error: "empty" };
    const type = sniffPhotoType(bytes);
    if (!type) return { error: "not_a_photo" };
    return { bytes, type };
  }
  return { error: "too_many_redirects" };
}

async function sha256Hex(bytes: Uint8Array): Promise<string> {
  const digest = await crypto.subtle.digest("SHA-256", new Uint8Array(bytes));
  return Array.from(new Uint8Array(digest))
    .map((byte) => byte.toString(16).padStart(2, "0"))
    .join("");
}

function redeemedJob(data: unknown): RedeemedJob | null {
  if (!data || typeof data !== "object" || Array.isArray(data)) return null;
  const record = data as Record<string, unknown>;
  const job = {
    job_id: String(record.job_id ?? ""),
    tenant_id: String(record.tenant_id ?? ""),
    product_id: String(record.product_id ?? ""),
    source_url: String(record.source_url ?? ""),
    attempts: Number(record.attempts ?? 1),
  };
  if (!UUID.test(job.job_id) || !UUID.test(job.tenant_id) || !job.source_url) {
    return null;
  }
  return job;
}

export async function runProductPhotoCopy(options: {
  client: PhotoCopyClient;
  payload: unknown;
  fetchFn: PhotoFetch;
  optimize: PhotoOptimizer;
}): Promise<PhotoCopyAnswer> {
  const { client, payload, fetchFn, optimize } = options;
  const ticket = parseTicket(payload);
  if (!ticket) return { status: 400, body: { ok: false, error: "invalid_ticket" } };

  const redeemed = await client.rpc("redeem_product_photo_copy_v1", {
    p_job_id: ticket.jobId,
    p_token: ticket.token,
  });
  if (redeemed.error) {
    return { status: 500, body: { ok: false, error: "redeem_failed" } };
  }
  const job = redeemedJob(redeemed.data);
  if (!job) return { status: 409, body: { ok: false, error: "ticket_not_valid" } };

  const finish = async (
    copiedUrl: string | null,
    optimizedUrl: string | null,
    errorCode: string | null,
  ) => {
    const result = await client.rpc("finish_product_photo_copy_v1", {
      p_job_id: ticket.jobId,
      p_token: ticket.token,
      p_copied_url: copiedUrl,
      p_copied_optimized_url: optimizedUrl,
      p_error_code: errorCode,
    });
    return result.error ? null : result.data;
  };

  let photo: { bytes: Uint8Array; type: PhotoType } | null = null;
  let lastError = "no_candidate";
  for (const candidate of originalPhotoCandidates(job.source_url)) {
    const download = await downloadPhoto(fetchFn, candidate);
    if ("bytes" in download) {
      photo = download;
      break;
    }
    lastError = download.error;
  }
  if (!photo) {
    await finish(null, null, lastError);
    return { status: 200, body: { ok: false, error: lastError } };
  }

  // Named by content: two products with the same photo share one file, and a
  // second copy of the same photo writes the same object.
  const name = (await sha256Hex(photo.bytes)).slice(0, 40);
  const bucket = client.storage.from(PHOTO_BUCKET);
  const mainPath = `inventory/products/main/${job.tenant_id}/${name}.${photo.type.extension}`;
  const stored = await bucket.upload(mainPath, photo.bytes, {
    contentType: photo.type.contentType,
    cacheControl: "31536000",
    upsert: true,
  });
  if (stored.error) {
    await finish(null, null, "storage_failed");
    return { status: 502, body: { ok: false, error: "storage_failed" } };
  }
  const mainUrl = bucket.getPublicUrl(mainPath).data.publicUrl;

  // Like the ERP's own uploads: an optimized JPEG beside the original. If it
  // cannot be made, the original serves both, as the ERP does.
  let optimizedUrl: string | null = null;
  let optimized: Uint8Array | null = null;
  if (!(job.attempts >= ORIGINAL_ONLY_FROM_ATTEMPT)) {
    try {
      optimized = optimize(photo.bytes);
    } catch (_) {
      optimized = null;
    }
  }
  if (optimized && optimized.length > 0) {
    const optimizedPath = `inventory/products/optimized/${job.tenant_id}/${name}_optimized.jpg`;
    const storedOptimized = await bucket.upload(optimizedPath, optimized, {
      contentType: "image/jpeg",
      cacheControl: "31536000",
      upsert: true,
    });
    if (!storedOptimized.error) {
      optimizedUrl = bucket.getPublicUrl(optimizedPath).data.publicUrl;
    }
  }

  const finished = await finish(mainUrl, optimizedUrl, null);
  if (!finished) {
    return { status: 500, body: { ok: false, error: "finish_failed" } };
  }
  return {
    status: 200,
    body: {
      ok: true,
      bytes: photo.bytes.length,
      optimizedBytes: optimized?.length ?? 0,
      // Whether the product still had that photo when the copy landed.
      replaced: (finished as Record<string, unknown>).replaced === true,
    },
  };
}
