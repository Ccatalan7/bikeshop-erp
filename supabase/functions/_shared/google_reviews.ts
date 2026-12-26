// Las reseñas de Google del local, para saber qué cliente ya dejó la suya
// (20261227000000). Llegan por dos lados:
//
// - Lo público (Places): las cinco más nuevas, sin permiso de nadie.
// - La cuenta que administra la ficha (Business Profile), si está conectada:
//   todas, con la respuesta del local.
//
// Aquí sólo se leen y se dejan en una misma forma. De qué cliente es cada una y
// cuánto se guarda lo decide la base (note_google_reviews_v1).

import { googleBusinessAccessToken, GoogleBusinessError } from "./google_business_connection.ts";

type Json = Record<string, unknown>;
type Db = {
  rpc: (name: string, args?: Record<string, unknown>) => PromiseLike<
    { data: unknown; error: { message?: string } | null }
  >;
};
type Fetch = typeof fetch;

export type GoogleReviewNote = {
  author_name: string;
  author_key: string | null;
  review_key: string | null;
  author_url: string | null;
  author_photo_url: string | null;
  stars: number;
  comment: string | null;
  reviewed_at: string;
  reply: string | null;
  replied_at: string | null;
};

const reviewsApi = "https://mybusiness.googleapis.com/v4/";
const accountsApi = "https://mybusinessaccountmanagement.googleapis.com/v1/accounts";
const starWords = ["ONE", "TWO", "THREE", "FOUR", "FIVE"];

export function reviewsFromPlaces(reviews: unknown): GoogleReviewNote[] {
  if (!Array.isArray(reviews)) return [];
  return (reviews as Json[]).flatMap((review) => {
    const author = words(review.author_name);
    const time = Number(review.time);
    const stars = Number(review.rating);
    if (!author || !Number.isFinite(time) || time <= 0 || !(stars >= 1 && stars <= 5)) return [];
    const url = words(review.author_url);
    return [{
      author_name: author,
      author_key: /\/contrib\/(\d+)/.exec(url ?? "")?.[1] ?? null,
      review_key: null,
      author_url: url,
      author_photo_url: words(review.profile_photo_url),
      stars: Math.round(stars),
      comment: words(review.text),
      reviewed_at: new Date(time * 1000).toISOString(),
      reply: null,
      replied_at: null,
    }];
  });
}

export function reviewsFromProfile(reviews: unknown): GoogleReviewNote[] {
  if (!Array.isArray(reviews)) return [];
  return (reviews as Json[]).flatMap((review) => {
    const reviewer = (review.reviewer ?? {}) as Json;
    const author = words(reviewer.displayName);
    const stars = starWords.indexOf(String(review.starRating)) + 1;
    const key = words(review.reviewId);
    const at = moment(review.createTime);
    // Quien la dejó sin nombre no se puede reconocer.
    if (!author || !stars || !key || !at) return [];
    const reply = (review.reviewReply ?? {}) as Json;
    return [{
      author_name: author,
      author_key: null,
      review_key: key,
      author_url: null,
      author_photo_url: words(reviewer.profilePhotoUrl),
      stars,
      comment: originalWords(review.comment),
      reviewed_at: at,
      reply: originalWords(reply.comment),
      replied_at: moment(reply.updateTime),
    }];
  });
}

/** Google agrega su traducción al texto: vale lo que escribió la persona. */
export function originalWords(value: unknown): string | null {
  const text = words(value);
  if (!text) return null;
  const original = /\(Original\)\s*([\s\S]+)$/.exec(text)?.[1];
  if (original) return original.trim();
  const [before, after] = text.split("(Translated by Google)");
  return words(before) ?? words(after);
}

/** Todas las reseñas con la cuenta del local; null si no está conectada. */
export async function readProfileReviews(
  { db, tenantId, location, request = fetch }: {
    db: Db;
    tenantId: string;
    location: string | null | undefined;
    request?: Fetch;
  },
): Promise<GoogleReviewNote[] | null> {
  const place = /(accounts\/\d+\/)?(locations\/\d+)$/.exec((location ?? "").trim());
  if (!place) return null;
  const accessToken = await googleBusinessAccessToken(db, tenantId, request);
  if (!accessToken) return null;
  const headers = { Authorization: `Bearer ${accessToken}` };
  // La lista de reseñas se pide por cuenta y local; el local puede venir solo.
  let account = place[1];
  if (!account) {
    const answer = await readJson(request, accountsApi, headers);
    const name = words(((answer.accounts as Json[] | undefined) ?? [])[0]?.name);
    if (!name) throw new GoogleBusinessError("google_account_missing");
    account = `${name}/`;
  }

  const notes: GoogleReviewNote[] = [];
  let pageToken = "";
  for (let page = 0; page < 100; page++) {
    const url = new URL(`${reviewsApi}${account}${place[2]}/reviews`);
    url.searchParams.set("pageSize", "50");
    if (pageToken) url.searchParams.set("pageToken", pageToken);
    const answer = await readJson(request, url.toString(), headers);
    notes.push(...reviewsFromProfile(answer.reviews));
    pageToken = words(answer.nextPageToken) ?? "";
    if (!pageToken) return notes;
  }
  throw new GoogleBusinessError("google_reviews_endless");
}

/** Guarda lo leído. Una falla aquí nunca detiene el resto de la pasada. */
export async function noteGoogleReviews(
  { db, tenantId, publicReviews, location, request = fetch }: {
    db: Db;
    tenantId: string;
    publicReviews: unknown;
    location: string | null | undefined;
    request?: Fetch;
  },
): Promise<Json> {
  const note = async (args: Json) => {
    const { data, error } = await db.rpc("note_google_reviews_v1", {
      p_tenant_id: tenantId,
      ...args,
    });
    if (error) throw new GoogleBusinessError("reviews_not_saved");
    return data as Json;
  };
  const answer: Json = {};
  try {
    answer.public = await note({ p_reviews: reviewsFromPlaces(publicReviews) });
    const all = await readProfileReviews({ db, tenantId, location, request });
    answer.account = all ? await note({ p_reviews: all, p_complete: true }) : "not_connected";
  } catch (failure) {
    // Sólo el código: un mensaje de Google puede traer identificadores.
    const code = failure instanceof GoogleBusinessError
      ? failure.message
      : (failure as Error)?.name === "TimeoutError"
      ? "timeout"
      : "unavailable";
    answer.error = code;
    await note({ p_reviews: [], p_error: code }).catch(() => {});
  }
  return answer;
}

function words(value: unknown): string | null {
  return typeof value === "string" ? value.trim() || null : null;
}

function moment(value: unknown): string | null {
  const at = typeof value === "string" ? Date.parse(value) : NaN;
  return Number.isFinite(at) ? new Date(at).toISOString() : null;
}

async function readJson(request: Fetch, url: string, headers: HeadersInit): Promise<Json> {
  const response = await request(url, { headers, signal: AbortSignal.timeout(15_000) });
  const payload = await response.json().catch(() => ({})) as Json;
  if (!response.ok) throw new GoogleBusinessError(`google_reviews_${response.status}`);
  return payload;
}
