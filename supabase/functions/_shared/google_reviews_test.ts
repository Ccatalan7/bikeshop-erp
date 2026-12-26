import { assertEquals } from "https://deno.land/std@0.168.0/testing/asserts.ts";
import {
  noteGoogleReviews,
  originalWords,
  readProfileReviews,
  reviewsFromPlaces,
  reviewsFromProfile,
} from "./google_reviews.ts";

const tenantId = "00000000-0000-4000-8000-000000000001";

function database(refreshToken: string | null, saved: Record<string, unknown>[] = []) {
  return {
    rpc: (name: string, args?: Record<string, unknown>) => {
      if (name === "get_google_business_refresh_token") {
        return Promise.resolve({ data: refreshToken, error: null });
      }
      saved.push({ name, ...args });
      return Promise.resolve({ data: { new: 1, matched: 1 }, error: null });
    },
  };
}

function google(pages: Record<string, unknown>, asked: string[] = []): typeof fetch {
  return ((input: string | URL | Request) => {
    const url = String(input instanceof Request ? input.url : input);
    if (url.startsWith("https://oauth2.googleapis.com/")) {
      return Promise.resolve(Response.json({ access_token: "synthetic" }));
    }
    asked.push(url);
    const token = new URL(url).searchParams.get("pageToken") ?? "";
    const key = url.includes("/reviews") ? `reviews:${token}` : "accounts";
    const body = pages[key];
    return Promise.resolve(
      body === undefined
        ? Response.json({ error: { code: 403 } }, { status: 403 })
        : Response.json(body),
    );
  }) as typeof fetch;
}

Deno.test("lo público: las cinco más nuevas, con el número de su autor", () => {
  assertEquals(
    reviewsFromPlaces([
      {
        author_name: "Tomás Quiroga ",
        author_url: "https://www.google.com/maps/contrib/1001/reviews",
        profile_photo_url: "https://example.invalid/a.png",
        rating: 5,
        text: "Quedó impecable.",
        time: 1797547920,
      },
      { author_name: "Sin texto", rating: 4, text: "", time: 1797547920 },
      { author_name: "", rating: 5, time: 1797547920 },
      { author_name: "Sin hora", rating: 5 },
    ]),
    [
      {
        author_name: "Tomás Quiroga",
        author_key: "1001",
        review_key: null,
        author_url: "https://www.google.com/maps/contrib/1001/reviews",
        author_photo_url: "https://example.invalid/a.png",
        stars: 5,
        comment: "Quedó impecable.",
        reviewed_at: new Date(1797547920 * 1000).toISOString(),
        reply: null,
        replied_at: null,
      },
      {
        author_name: "Sin texto",
        author_key: null,
        review_key: null,
        author_url: null,
        author_photo_url: null,
        stars: 4,
        comment: null,
        reviewed_at: new Date(1797547920 * 1000).toISOString(),
        reply: null,
        replied_at: null,
      },
    ],
  );
  assertEquals(reviewsFromPlaces(undefined), []);
});

Deno.test("la cuenta del local: estrellas en palabras, su respuesta y nadie sin nombre", () => {
  const [first, ...rest] = reviewsFromProfile([
    {
      reviewId: "r-1",
      reviewer: { displayName: "Tomás Quiroga" },
      starRating: "FOUR",
      comment: "(Translated by Google) Great\n\n(Original)\nMuy bueno",
      createTime: "2026-12-17T22:52:00.123Z",
      reviewReply: { comment: "Gracias, Tomás.", updateTime: "2026-12-18T14:00:00Z" },
    },
    {
      reviewId: "r-2",
      reviewer: { isAnonymous: true },
      starRating: "FIVE",
      createTime: "2026-12-17T22:52:00Z",
    },
    {
      reviewId: "r-3",
      reviewer: { displayName: "Sin estrellas" },
      createTime: "2026-12-17T22:52:00Z",
    },
  ]);
  assertEquals(rest, []);
  assertEquals([first.stars, first.comment, first.reply, first.review_key, first.reviewed_at], [
    4,
    "Muy bueno",
    "Gracias, Tomás.",
    "r-1",
    "2026-12-17T22:52:00.123Z",
  ]);
});

Deno.test("vale lo que escribió la persona, no la traducción de Google", () => {
  assertEquals(originalWords("Muy bueno\n\n(Translated by Google)\nVery good"), "Muy bueno");
  assertEquals(originalWords("(Translated by Google) Very good"), "Very good");
  assertEquals(originalWords("  "), null);
});

Deno.test("sin la cuenta conectada no se le pregunta nada a Google", async () => {
  const asked: string[] = [];
  assertEquals(
    await readProfileReviews({
      db: database(null),
      tenantId,
      location: "accounts/1/locations/2",
      request: google({}, asked),
    }),
    null,
  );
  assertEquals(asked, []);
});

Deno.test("lee todas las páginas, y busca la cuenta si el local viene solo", async () => {
  const review = (id: string) => ({
    reviewId: id,
    reviewer: { displayName: `Persona ${id}` },
    starRating: "FIVE",
    createTime: "2026-12-17T22:52:00Z",
  });
  const asked: string[] = [];
  const notes = await readProfileReviews({
    db: database("synthetic"),
    tenantId,
    location: "locations/2",
    request: google({
      accounts: { accounts: [{ name: "accounts/1" }] },
      "reviews:": { reviews: [review("a")], nextPageToken: "two" },
      "reviews:two": { reviews: [review("b")] },
    }, asked),
  });
  assertEquals(notes?.map((note) => note.review_key), ["a", "b"]);
  assertEquals(asked.length, 3);
  assertEquals(
    asked[1].startsWith("https://mybusiness.googleapis.com/v4/accounts/1/locations/2/reviews?"),
    true,
  );
});

Deno.test("si la cuenta falla, lo público queda guardado y se anota sólo el código", async () => {
  const saved: Record<string, unknown>[] = [];
  const answer = await noteGoogleReviews({
    db: database("synthetic", saved),
    tenantId,
    publicReviews: [{ author_name: "Tomás", rating: 5, time: 1797547920 }],
    location: "accounts/1/locations/2",
    request: google({}),
  });
  assertEquals(answer.error, "google_reviews_403");
  assertEquals(
    saved.map((call) => [(call.p_reviews as unknown[]).length, call.p_complete, call.p_error]),
    [
      [1, undefined, undefined],
      [0, undefined, "google_reviews_403"],
    ],
  );
});
