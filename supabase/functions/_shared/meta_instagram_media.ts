// The shop's Instagram photos for the site collage (2026-12-01).
//
// The owner, on the video of the home: «podemos hacer como una integración
// que sea un bloque como integrado de Instagram… como un collage… de las
// últimas publicaciones o las historias». The editor's «Galería» gained the
// «Collage» layout and the «Instagram» source; this is what feeds it.
//
// Instagram answers only the stories of the last 24 hours, and the links of
// its photos are signed and expire. Every quarter of an hour the scheduled
// sweep of the channel reads the account (its live stories and its latest
// posts), uploads each new photo to the site's public folder
// (`vinabike-assets/website/instagram/<tenant>/`) and records it with
// `record_website_instagram_media_v1`, which keeps it in the site's settings
// (`instagram_media_v1`) where the store and the editor read it. A story
// stays after Instagram lets it expire; what the owner deletes on Instagram
// leaves. The Page token is sent to the Graph API only, never to the CDN;
// Meta's links are used once and never stored.
//
// The same read feeds the daily record of the account (2026-12-16): what was
// published, its likes and comments, and how many people follow it.

import type { MetaFetch } from "./meta_contact_profile.ts";
import { interpretMetaGraphFailure } from "./meta_contact_profile.ts";
import { trustedMetaMediaUrl } from "./meta_media_sources.ts";
import { type MetaMediaClient, sniffContentType } from "./meta_message_media.ts";

type JsonRecord = Record<string, unknown>;

export const INSTAGRAM_MEDIA_BUCKET = "vinabike-assets";
/** A first read finds the latest posts at once; the rest wait a run. */
export const INSTAGRAM_UPLOADS_PER_RUN = 20;
const POSTS_PER_READ = 25;
const GRAPH_REQUEST_TIMEOUT_MS = 10_000;
const DOWNLOAD_TIMEOUT_MS = 30_000;
const MAX_REDIRECTS = 3;
const MAX_IMAGE_BYTES = 12 * 1024 * 1024;
const EXTENSION_BY_TYPE: Record<string, string> = {
  "image/jpeg": "jpg",
  "image/png": "png",
  "image/webp": "webp",
};
const MEDIA_TYPES: ReadonlySet<string> = new Set(["IMAGE", "VIDEO", "CAROUSEL_ALBUM"]);

/** What one run did, in counts and codes: never an id, a link or a caption. */
export type InstagramCollageSweep = {
  read: boolean;
  added: number;
  removed: number;
  stored: number | null;
  errors: string[];
};

/** One photo of the account the site can show. */
export type InstagramMediaCandidate = {
  id: string;
  kind: "story" | "post";
  type: "IMAGE" | "VIDEO" | "CAROUSEL_ALBUM";
  permalink: string | null;
  takenAt: string;
  source: string;
};

function asRecord(value: unknown): JsonRecord | null {
  return value !== null && typeof value === "object" && !Array.isArray(value)
    ? value as JsonRecord
    : null;
}

function text(value: unknown, max = 300): string | null {
  if (typeof value !== "string") return null;
  const trimmed = value.trim();
  return trimmed && trimmed.length <= max ? trimmed : null;
}

const STORY_FIELDS = "id,media_type,media_url,thumbnail_url,permalink,timestamp";
const POST_FIELDS =
  "id,media_type,media_product_type,media_url,thumbnail_url,permalink,timestamp," +
  "like_count,comments_count,children{media_type,media_url,thumbnail_url}";

export function instagramEdgeUrl(
  graphVersion: string,
  accountId: string,
  edge: "stories" | "media",
): string {
  const url = new URL(
    `https://graph.facebook.com/${graphVersion}/${encodeURIComponent(accountId)}/${edge}`,
  );
  url.searchParams.set("fields", edge === "stories" ? STORY_FIELDS : POST_FIELDS);
  url.searchParams.set("limit", edge === "stories" ? "50" : String(POSTS_PER_READ));
  return url.toString();
}

/** The account itself, for how many people follow it. */
export function instagramProfileUrl(graphVersion: string, accountId: string): string {
  const url = new URL(
    `https://graph.facebook.com/${graphVersion}/${encodeURIComponent(accountId)}`,
  );
  url.searchParams.set("fields", "followers_count,media_count");
  return url.toString();
}

/** A link on Instagram itself, or none: the collage never links elsewhere. */
export function instagramPermalink(value: unknown): string | null {
  const raw = text(value, 255);
  if (!raw) return null;
  try {
    const url = new URL(raw);
    if (url.protocol !== "https:" || url.hostname !== "www.instagram.com") return null;
    const link = `https://www.instagram.com${url.pathname}`;
    return /^https:\/\/www\.instagram\.com\/[A-Za-z0-9_.\/-]{1,200}$/.test(link) ? link : null;
  } catch {
    return null;
  }
}

/** The photo the collage shows: the image itself, a video's cover, or the
 * first piece of an album. Only Meta's own CDN hosts. */
export function instagramImageSource(item: JsonRecord): string | null {
  const type = text(item.media_type);
  if (type === "VIDEO") return trustedMetaMediaUrl(item.thumbnail_url);
  const own = trustedMetaMediaUrl(item.media_url);
  if (own || type !== "CAROUSEL_ALBUM") return own;
  const children = asRecord(item.children)?.data;
  if (!Array.isArray(children)) return null;
  for (const raw of children) {
    const child = asRecord(raw);
    if (!child) continue;
    const source = text(child.media_type) === "VIDEO"
      ? trustedMetaMediaUrl(child.thumbnail_url)
      : trustedMetaMediaUrl(child.media_url);
    if (source) return source;
  }
  return null;
}

/** Instagram writes `2026-12-01T10:00:00+0000`, without the colon. */
function instagramTime(value: unknown): string | null {
  const raw = text(value, 40);
  if (!raw) return null;
  const at = new Date(raw.replace(/([+-]\d{2})(\d{2})$/, "$1:$2"));
  return Number.isNaN(at.getTime()) ? null : at.toISOString();
}

/** The photos of one Graph answer, newest first. An item without a photo
 * (a video with licensed audio, an ad) is left out. */
export function instagramCandidates(
  kind: "story" | "post",
  body: unknown,
): InstagramMediaCandidate[] {
  const data = asRecord(body)?.data;
  if (!Array.isArray(data)) return [];
  const candidates: InstagramMediaCandidate[] = [];
  for (const raw of data) {
    const item = asRecord(raw);
    if (!item) continue;
    const id = text(item.id, 100);
    const type = text(item.media_type);
    const takenAt = instagramTime(item.timestamp);
    if (!id || !/^[A-Za-z0-9_]{1,100}$/.test(id)) continue;
    if (!type || !MEDIA_TYPES.has(type)) continue;
    if (kind === "post" && text(item.media_product_type) === "AD") continue;
    if (!takenAt) continue;
    const source = instagramImageSource(item);
    if (!source) continue;
    candidates.push({
      id,
      kind,
      type: type as InstagramMediaCandidate["type"],
      permalink: instagramPermalink(item.permalink),
      takenAt,
      source,
    });
  }
  return candidates.sort((a, b) => b.takenAt.localeCompare(a.takenAt));
}

/** One story or post as the daily record keeps it: when, and how it did. An
 * account that hides its likes answers none, which is not zero. */
export type InstagramPublication = {
  id: string;
  kind: "story" | "post";
  permalink: string | null;
  published_at: string;
  likes: number | null;
  comments: number | null;
};

function count(value: unknown): number | null {
  return typeof value === "number" && Number.isSafeInteger(value) && value >= 0 ? value : null;
}

/** Everything one Graph answer lists, with a photo or not. An ad is not a
 * publication of the account. */
export function instagramPublications(
  kind: "story" | "post",
  body: unknown,
): InstagramPublication[] {
  const data = asRecord(body)?.data;
  if (!Array.isArray(data)) return [];
  const publications: InstagramPublication[] = [];
  for (const raw of data) {
    const item = asRecord(raw);
    const id = text(item?.id, 100);
    const publishedAt = instagramTime(item?.timestamp);
    if (!item || !id || !/^[A-Za-z0-9_]{1,100}$/.test(id) || !publishedAt) continue;
    if (text(item.media_product_type) === "AD") continue;
    publications.push({
      id,
      kind,
      permalink: instagramPermalink(item.permalink),
      published_at: publishedAt,
      likes: count(item.like_count),
      comments: count(item.comments_count),
    });
  }
  return publications;
}

/** The ids one Graph answer lists, photo or not: what is still on Instagram. */
export function instagramListedIds(body: unknown): string[] {
  const data = asRecord(body)?.data;
  if (!Array.isArray(data)) return [];
  return data
    .map((raw) => text(asRecord(raw)?.id, 100))
    .filter((id): id is string => !!id && /^[A-Za-z0-9_]{1,100}$/.test(id));
}

async function readGraphEdge(params: {
  url: string;
  accessToken: string;
  fetchImpl: MetaFetch;
}): Promise<{ ok: true; body: unknown } | { ok: false; error: string }> {
  try {
    const response = await params.fetchImpl(params.url, {
      headers: { Authorization: `Bearer ${params.accessToken}` },
      signal: AbortSignal.timeout(GRAPH_REQUEST_TIMEOUT_MS),
    });
    const body = await response.json().catch(() => ({}));
    if (response.status >= 200 && response.status < 300) return { ok: true, body };
    return { ok: false, error: interpretMetaGraphFailure(response.status, body).error };
  } catch (_) {
    return { ok: false, error: "network" };
  }
}

/** The daily record of the account (`web_presence_instagram_*`, 2026-12-16):
 * what it published and how it did come with the same read; how many people
 * follow it is asked only when the database says it is due. The answer is the
 * codes of what failed: the collage does not wait for this. */
async function recordInstagramPresence(params: {
  client: MetaMediaClient;
  channelId: string;
  accountId: string;
  graphVersion: string;
  accessToken: string;
  stories: unknown | null;
  posts: unknown | null;
  fetchImpl: MetaFetch;
}): Promise<string[]> {
  const errors: string[] = [];
  const record = async (args: JsonRecord): Promise<JsonRecord | null> => {
    const { data, error } = await params.client.rpc("record_web_presence_instagram_v1", {
      p_channel_id: params.channelId,
      ...args,
    });
    if (error) errors.push(`presence_${error.code ?? "rpc_error"}`);
    return error ? null : asRecord(data);
  };
  try {
    const answer = await record({
      p_media: [
        ...instagramPublications("story", params.stories),
        ...instagramPublications("post", params.posts),
      ],
      p_live_story_ids: params.stories === null ? null : instagramListedIds(params.stories),
      p_listed_post_ids: params.posts === null ? null : instagramListedIds(params.posts),
    });
    if (answer?.profile_due !== true) return errors;
    const profile = await readGraphEdge({
      url: instagramProfileUrl(params.graphVersion, params.accountId),
      accessToken: params.accessToken,
      fetchImpl: params.fetchImpl,
    });
    if (!profile.ok) return [...errors, `profile_${profile.error}`];
    const followers = count(asRecord(profile.body)?.followers_count);
    const posts = count(asRecord(profile.body)?.media_count);
    if (followers === null || posts === null) return [...errors, "profile_unreadable"];
    await record({ p_followers: followers, p_posts: posts });
  } catch (_) {
    errors.push("presence_failed");
  }
  return errors;
}

async function readBounded(response: Response, maxBytes: number): Promise<Uint8Array> {
  const reader = response.body?.getReader();
  if (!reader) return new Uint8Array(0);
  const chunks: Uint8Array[] = [];
  let total = 0;
  try {
    while (true) {
      const { done, value } = await reader.read();
      if (done) break;
      total += value.byteLength;
      if (total > maxBytes) {
        await reader.cancel().catch(() => {});
        throw new Error("image_too_large");
      }
      chunks.push(value);
    }
  } finally {
    reader.releaseLock();
  }
  const bytes = new Uint8Array(total);
  let offset = 0;
  for (const chunk of chunks) {
    bytes.set(chunk, offset);
    offset += chunk.byteLength;
  }
  return bytes;
}

/** Downloads one photo from Meta's CDN, following a redirect only to another
 * of Meta's hosts. JPEG, PNG or WebP only. */
export async function downloadInstagramImage(
  source: string,
  fetchImpl: MetaFetch,
): Promise<{ ok: true; bytes: Uint8Array; contentType: string } | { ok: false; error: string }> {
  let current: string | null = trustedMetaMediaUrl(source);
  for (let hop = 0; hop <= MAX_REDIRECTS; hop++) {
    if (!current) return { ok: false, error: "untrusted_media_host" };
    let response: Response;
    try {
      response = await fetchImpl(current, {
        redirect: "manual",
        signal: AbortSignal.timeout(DOWNLOAD_TIMEOUT_MS),
      });
    } catch (_) {
      return { ok: false, error: "download_network" };
    }
    if (response.status >= 300 && response.status < 400) {
      const location = response.headers.get("location");
      await response.body?.cancel().catch(() => {});
      try {
        current = location ? trustedMetaMediaUrl(new URL(location, current).toString()) : null;
      } catch {
        current = null;
      }
      continue;
    }
    if (!response.ok) {
      await response.body?.cancel().catch(() => {});
      return { ok: false, error: `download_${response.status}` };
    }
    let bytes: Uint8Array;
    try {
      bytes = await readBounded(response, MAX_IMAGE_BYTES);
    } catch (error) {
      return {
        ok: false,
        error: error instanceof Error && error.message === "image_too_large"
          ? "image_too_large"
          : "download_interrupted",
      };
    }
    const contentType = sniffContentType(bytes);
    if (!contentType || !EXTENSION_BY_TYPE[contentType]) {
      return { ok: false, error: "unsupported_image_type" };
    }
    return { ok: true, bytes, contentType };
  }
  return { ok: false, error: "download_too_many_redirects" };
}

/** Where a photo lives in the site's public folder. */
export function instagramStoragePath(tenantId: string, mediaId: string, extension: string): string {
  const name = mediaId.replace(/[^A-Za-z0-9_.-]/g, "-");
  return `website/instagram/${tenantId}/${name}.${extension}`;
}

/** Reads the account, uploads what is new and records it. Never throws. */
export async function syncInstagramCollageMedia(params: {
  client: MetaMediaClient;
  channelId: string;
  accountId: string;
  graphVersion: string;
  /** The project's public URL (`SUPABASE_URL`), for the photos' links. */
  publicUrl: string;
  fetchImpl?: MetaFetch;
  uploadLimit?: number;
}): Promise<InstagramCollageSweep> {
  const sweep: InstagramCollageSweep = {
    read: false,
    added: 0,
    removed: 0,
    stored: null,
    errors: [],
  };
  const fetchImpl = params.fetchImpl ?? fetch;
  try {
    const { data: stateData, error: stateError } = await params.client.rpc(
      "website_instagram_media_state_v1",
      { p_channel_id: params.channelId },
    );
    const state = asRecord(stateData);
    const tenantId = text(state?.tenant_id, 36);
    if (stateError || !tenantId || !/^[0-9a-f-]{36}$/.test(tenantId)) {
      sweep.errors.push(
        stateError ? `state_${stateError.code ?? "rpc_error"}` : "state_unavailable",
      );
      return sweep;
    }
    const known = new Set(
      (Array.isArray(state?.ids) ? state.ids : []).filter((id): id is string =>
        typeof id === "string"
      ),
    );
    const record = async (args: {
      items: JsonRecord[];
      liveStories: string[] | null;
      listedPosts: string[] | null;
      error: string | null;
    }) => {
      const { data, error } = await params.client.rpc("record_website_instagram_media_v1", {
        p_channel_id: params.channelId,
        p_items: args.items,
        p_live_story_ids: args.liveStories,
        p_listed_post_ids: args.listedPosts,
        p_error: args.error,
      });
      if (error) {
        sweep.errors.push(`record_${error.code ?? "rpc_error"}`);
        return;
      }
      const answer = asRecord(data);
      sweep.added = Number(answer?.added) || 0;
      sweep.removed = Number(answer?.removed) || 0;
      sweep.stored = Number.isFinite(Number(answer?.stored)) ? Number(answer?.stored) : null;
    };

    const { data: credentialData, error: credentialError } = await params.client.rpc(
      "get_meta_channel_access_token",
      { p_channel_id: params.channelId },
    );
    const rawToken = asRecord(credentialData)?.access_token;
    const accessToken = typeof rawToken === "string" && rawToken ? rawToken : null;
    if (credentialError || !accessToken) {
      sweep.errors.push("credential_unavailable");
      await record({
        items: [],
        liveStories: null,
        listedPosts: null,
        error: "credential_unavailable",
      });
      return sweep;
    }

    const [stories, posts] = await Promise.all([
      readGraphEdge({
        url: instagramEdgeUrl(params.graphVersion, params.accountId, "stories"),
        accessToken,
        fetchImpl,
      }),
      readGraphEdge({
        url: instagramEdgeUrl(params.graphVersion, params.accountId, "media"),
        accessToken,
        fetchImpl,
      }),
    ]);
    if (!stories.ok) sweep.errors.push(`stories_${stories.error}`);
    if (!posts.ok) sweep.errors.push(`posts_${posts.error}`);
    sweep.read = stories.ok || posts.ok;
    sweep.errors.push(
      ...await recordInstagramPresence({
        client: params.client,
        channelId: params.channelId,
        accountId: params.accountId,
        graphVersion: params.graphVersion,
        accessToken,
        stories: stories.ok ? stories.body : null,
        posts: posts.ok ? posts.body : null,
        fetchImpl,
      }),
    );

    const candidates = [
      ...(stories.ok ? instagramCandidates("story", stories.body) : []),
      ...(posts.ok ? instagramCandidates("post", posts.body) : []),
    ]
      .filter((candidate) => !known.has(candidate.id))
      .sort((a, b) => b.takenAt.localeCompare(a.takenAt))
      .slice(0, params.uploadLimit ?? INSTAGRAM_UPLOADS_PER_RUN);

    const items: JsonRecord[] = [];
    const bucket = params.client.storage.from(INSTAGRAM_MEDIA_BUCKET);
    const base = params.publicUrl.replace(/\/+$/, "");
    for (const candidate of candidates) {
      const download = await downloadInstagramImage(candidate.source, fetchImpl);
      if (!download.ok) {
        sweep.errors.push(download.error);
        continue;
      }
      const path = instagramStoragePath(
        tenantId,
        candidate.id,
        EXTENSION_BY_TYPE[download.contentType],
      );
      const { error: uploadError } = await bucket.upload(
        path,
        new Blob([download.bytes.slice().buffer as ArrayBuffer], { type: download.contentType }),
        { contentType: download.contentType, upsert: true },
      );
      if (uploadError) {
        sweep.errors.push("storage_upload_failed");
        continue;
      }
      items.push({
        id: candidate.id,
        kind: candidate.kind,
        type: candidate.type,
        image: `${base}/storage/v1/object/public/${INSTAGRAM_MEDIA_BUCKET}/${path}`,
        permalink: candidate.permalink,
        taken_at: candidate.takenAt,
        origin: "api",
      });
    }

    await record({
      items,
      liveStories: stories.ok ? instagramListedIds(stories.body) : null,
      listedPosts: posts.ok ? instagramListedIds(posts.body) : null,
      error: !stories.ok ? `stories_${stories.error}` : !posts.ok ? `posts_${posts.error}` : null,
    });
  } catch (_) {
    sweep.errors.push("collage_failed");
  }
  return sweep;
}
