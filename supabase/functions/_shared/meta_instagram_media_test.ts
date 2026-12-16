import { assertEquals } from "https://deno.land/std@0.168.0/testing/asserts.ts";
import {
  instagramCandidates,
  instagramEdgeUrl,
  instagramPermalink,
  instagramPublications,
  instagramStoragePath,
  syncInstagramCollageMedia,
} from "./meta_instagram_media.ts";

const TENANT = "5443b130-cc28-45af-a420-cd500b288890";
const CHANNEL = "56ddb81e-b765-4b60-96d4-2c96206c59fc";
const PUBLIC = "https://xzdvtzdqjeyqxnkqprtf.supabase.co";
const JPEG = new Uint8Array([0xff, 0xd8, 0xff, 0xe0, 1, 2, 3, 4]);

Deno.test("a story or a post gives the photo the collage shows", () => {
  const stories = instagramCandidates("story", {
    data: [
      {
        id: "111",
        media_type: "IMAGE",
        media_url: "https://scontent.cdninstagram.com/v/story-photo.jpg?oe=1",
        permalink: "https://www.instagram.com/stories/vina.bike/111/?utm=1",
        timestamp: "2026-12-01T10:00:00+0000",
      },
      {
        // A video story shows its cover.
        id: "112",
        media_type: "VIDEO",
        media_url: "https://video.cdninstagram.com/v/story.mp4",
        thumbnail_url: "https://scontent.cdninstagram.com/v/story-cover.jpg",
        timestamp: "2026-12-01T11:00:00+0000",
      },
      {
        // A video with licensed audio comes without its file and has no cover.
        id: "113",
        media_type: "VIDEO",
        timestamp: "2026-12-01T12:00:00+0000",
      },
      {
        // Never a host outside Meta's CDN.
        id: "114",
        media_type: "IMAGE",
        media_url: "https://evil.example.com/photo.jpg",
        timestamp: "2026-12-01T12:30:00+0000",
      },
    ],
  });
  assertEquals(stories.map((story) => [story.id, story.source, story.takenAt]), [
    ["112", "https://scontent.cdninstagram.com/v/story-cover.jpg", "2026-12-01T11:00:00.000Z"],
    ["111", "https://scontent.cdninstagram.com/v/story-photo.jpg?oe=1", "2026-12-01T10:00:00.000Z"],
  ]);
  assertEquals(stories[1].permalink, "https://www.instagram.com/stories/vina.bike/111/");

  const posts = instagramCandidates("post", {
    data: [
      {
        // An album shows its first piece.
        id: "201",
        media_type: "CAROUSEL_ALBUM",
        media_product_type: "FEED",
        permalink: "https://www.instagram.com/p/DZ0pNr-GXUU/",
        timestamp: "2026-06-20T15:00:00+0000",
        children: {
          data: [
            { media_type: "IMAGE", media_url: "https://scontent.cdninstagram.com/v/album-1.jpg" },
            { media_type: "IMAGE", media_url: "https://scontent.cdninstagram.com/v/album-2.jpg" },
          ],
        },
      },
      {
        // An ad is not one of the shop's posts.
        id: "202",
        media_type: "IMAGE",
        media_product_type: "AD",
        media_url: "https://scontent.cdninstagram.com/v/ad.jpg",
        timestamp: "2026-06-21T15:00:00+0000",
      },
    ],
  });
  assertEquals(posts.map((post) => [post.id, post.source]), [
    ["201", "https://scontent.cdninstagram.com/v/album-1.jpg"],
  ]);
});

Deno.test("a link leaves only for Instagram, without what follows its path", () => {
  assertEquals(
    instagramPermalink("https://www.instagram.com/p/DgWBXfKgSKD/?igsh=x"),
    "https://www.instagram.com/p/DgWBXfKgSKD/",
  );
  assertEquals(instagramPermalink("https://instagram.com.evil.example/p/1/"), null);
  assertEquals(instagramPermalink("http://www.instagram.com/p/1/"), null);
  assertEquals(instagramPermalink(null), null);
});

Deno.test("the edges ask for the fields the collage needs", () => {
  const stories = new URL(instagramEdgeUrl("v25.0", "17841400000000000", "stories"));
  assertEquals(stories.pathname, "/v25.0/17841400000000000/stories");
  assertEquals(
    stories.searchParams.get("fields"),
    "id,media_type,media_url,thumbnail_url,permalink,timestamp",
  );
  const media = new URL(instagramEdgeUrl("v25.0", "17841400000000000", "media"));
  assertEquals(media.searchParams.get("limit"), "25");
  assertEquals(instagramStoragePath(TENANT, "archive:2026-08-21-1", "jpg"),
    `website/instagram/${TENANT}/archive-2026-08-21-1.jpg`);
});

type Call = { name: string; args: Record<string, unknown> };

function fakeDatabase(responses: Record<string, unknown>) {
  const calls: Call[] = [];
  const uploads: string[] = [];
  return {
    calls,
    uploads,
    client: {
      rpc(name: string, args: Record<string, unknown>) {
        calls.push({ name, args });
        return Promise.resolve({ data: responses[name] ?? null, error: null });
      },
      storage: {
        from(_bucket: string) {
          return {
            upload(path: string, _body: Blob, _options: { contentType: string; upsert: boolean }) {
              uploads.push(path);
              return Promise.resolve({ error: null });
            },
            remove(_paths: string[]) {
              return Promise.resolve({ error: null });
            },
          };
        },
      },
    },
  };
}

Deno.test("a read uploads what is new and says what Instagram still lists", async () => {
  const { client, calls, uploads } = fakeDatabase({
    website_instagram_media_state_v1: { tenant_id: TENANT, ids: ["900"] },
    get_meta_channel_access_token: { access_token: "page-token" },
    record_website_instagram_media_v1: { stored: 3, added: 2, removed: 1, changed: true },
  });
  const requests: { url: string; auth: string | null }[] = [];
  const fetchImpl = (url: string, init?: RequestInit) => {
    requests.push({ url, auth: new Headers(init?.headers).get("authorization") });
    if (url.includes("/stories?")) {
      return Promise.resolve(Response.json({
        data: [{
          id: "301",
          media_type: "IMAGE",
          media_url: "https://scontent.cdninstagram.com/v/new-story.jpg",
          timestamp: "2026-12-01T10:00:00+0000",
        }],
      }));
    }
    if (url.includes("/media?")) {
      return Promise.resolve(Response.json({
        data: [
          {
            id: "401",
            media_type: "IMAGE",
            media_product_type: "FEED",
            media_url: "https://scontent.cdninstagram.com/v/new-post.jpg",
            permalink: "https://www.instagram.com/p/NEW/",
            timestamp: "2026-11-30T10:00:00+0000",
          },
          {
            // Already kept: not downloaded again.
            id: "900",
            media_type: "IMAGE",
            media_url: "https://scontent.cdninstagram.com/v/old.jpg",
            timestamp: "2026-11-01T10:00:00+0000",
          },
        ],
      }));
    }
    if (url.startsWith("https://scontent.cdninstagram.com/")) {
      return Promise.resolve(new Response(JPEG, { headers: { "content-type": "image/jpeg" } }));
    }
    return Promise.resolve(new Response("{}", { status: 404 }));
  };

  const sweep = await syncInstagramCollageMedia({
    client,
    channelId: CHANNEL,
    accountId: "17841400000000000",
    graphVersion: "v25.0",
    publicUrl: `${PUBLIC}/`,
    fetchImpl,
  });

  assertEquals(sweep, { read: true, added: 2, removed: 1, stored: 3, errors: [] });
  assertEquals(uploads, [
    `website/instagram/${TENANT}/301.jpg`,
    `website/instagram/${TENANT}/401.jpg`,
  ]);
  // The token goes to the Graph API and never to the CDN.
  for (const request of requests) {
    assertEquals(
      request.auth !== null,
      request.url.startsWith("https://graph.facebook.com/"),
      request.url,
    );
  }
  assertEquals(requests.some((request) => request.url.includes("old.jpg")), false);
  const record = calls.find((call) => call.name === "record_website_instagram_media_v1");
  assertEquals(record?.args, {
    p_channel_id: CHANNEL,
    p_items: [
      {
        id: "301",
        kind: "story",
        type: "IMAGE",
        image: `${PUBLIC}/storage/v1/object/public/vinabike-assets/website/instagram/${TENANT}/301.jpg`,
        permalink: null,
        taken_at: "2026-12-01T10:00:00.000Z",
        origin: "api",
      },
      {
        id: "401",
        kind: "post",
        type: "IMAGE",
        image: `${PUBLIC}/storage/v1/object/public/vinabike-assets/website/instagram/${TENANT}/401.jpg`,
        permalink: "https://www.instagram.com/p/NEW/",
        taken_at: "2026-11-30T10:00:00.000Z",
        origin: "api",
      },
    ],
    p_live_story_ids: ["301"],
    p_listed_post_ids: ["401", "900"],
    p_error: null,
  });
  // Nothing of Instagram's links or the token leaves in the answer.
  const serialized = JSON.stringify(sweep);
  for (const secret of ["page-token", "cdninstagram", "301", "401", "NEW"]) {
    assertEquals(serialized.includes(secret), false, secret);
  }
});

Deno.test("without the channel's token Instagram is not asked", async () => {
  const { client, calls } = fakeDatabase({
    website_instagram_media_state_v1: { tenant_id: TENANT, ids: [] },
    get_meta_channel_access_token: null,
    record_website_instagram_media_v1: { stored: 0, added: 0, removed: 0, changed: false },
  });
  const requests: string[] = [];
  const sweep = await syncInstagramCollageMedia({
    client,
    channelId: CHANNEL,
    accountId: "17841400000000000",
    graphVersion: "v25.0",
    publicUrl: PUBLIC,
    fetchImpl: (url: string) => {
      requests.push(url);
      return Promise.resolve(new Response("{}"));
    },
  });
  assertEquals(requests, []);
  assertEquals(sweep.errors, ["credential_unavailable"]);
  assertEquals(
    calls.find((call) => call.name === "record_website_instagram_media_v1")?.args.p_error,
    "credential_unavailable",
  );
});

Deno.test("a refused /stories keeps the stories and still reads the posts", async () => {
  const { client, calls } = fakeDatabase({
    website_instagram_media_state_v1: { tenant_id: TENANT, ids: [] },
    get_meta_channel_access_token: { access_token: "page-token" },
    record_website_instagram_media_v1: { stored: 1, added: 1, removed: 0, changed: true },
  });
  const sweep = await syncInstagramCollageMedia({
    client,
    channelId: CHANNEL,
    accountId: "17841400000000000",
    graphVersion: "v25.0",
    publicUrl: PUBLIC,
    fetchImpl: (url: string) => {
      if (url.includes("/stories?")) {
        return Promise.resolve(Response.json({ error: { code: 10 } }, { status: 403 }));
      }
      if (url.includes("/media?")) {
        return Promise.resolve(Response.json({
          data: [{
            id: "501",
            media_type: "IMAGE",
            media_url: "https://scontent.cdninstagram.com/v/p.jpg",
            timestamp: "2026-11-30T10:00:00+0000",
          }],
        }));
      }
      return Promise.resolve(new Response(JPEG));
    },
  });
  assertEquals(sweep.read, true);
  assertEquals(sweep.errors, ["stories_graph_10"]);
  const args = calls.find((call) => call.name === "record_website_instagram_media_v1")?.args;
  // A null list leaves the stories as they are: a refusal is not a deletion.
  assertEquals(args?.p_live_story_ids, null);
  assertEquals(args?.p_listed_post_ids, ["501"]);
  assertEquals(args?.p_error, "stories_graph_10");
  const daily = calls.find((call) => call.name === "record_web_presence_instagram_v1")?.args;
  assertEquals(daily?.p_live_story_ids, null);
  assertEquals(daily?.p_listed_post_ids, ["501"]);
});

Deno.test("the daily record keeps every publication with how it did", () => {
  const body = {
    data: [
      {
        // Licensed audio: Instagram gives no photo, and it was published all
        // the same.
        id: "601",
        media_type: "VIDEO",
        media_product_type: "REELS",
        permalink: "https://www.instagram.com/reel/ABC/?igsh=x",
        timestamp: "2026-12-14T13:30:00+0000",
        like_count: 12,
        comments_count: 0,
      },
      // The account hides its likes: none is not zero.
      { id: "602", media_type: "IMAGE", timestamp: "2026-12-10T13:30:00+0000", comments_count: 3 },
      { id: "603", media_type: "IMAGE", media_product_type: "AD", timestamp: "2026-12-10T13:30:00+0000" },
      { id: "604", media_type: "IMAGE", timestamp: "ayer" },
    ],
  };
  assertEquals(instagramPublications("post", body), [
    {
      id: "601",
      kind: "post",
      permalink: "https://www.instagram.com/reel/ABC/",
      published_at: "2026-12-14T13:30:00.000Z",
      likes: 12,
      comments: 0,
    },
    {
      id: "602",
      kind: "post",
      permalink: null,
      published_at: "2026-12-10T13:30:00.000Z",
      likes: null,
      comments: 3,
    },
  ]);
  assertEquals(instagramPublications("story", { error: { code: 10 } }), []);
});

Deno.test("who follows the account is asked only when it is due", async () => {
  for (const due of [true, false]) {
    const { client, calls } = fakeDatabase({
      website_instagram_media_state_v1: { tenant_id: TENANT, ids: ["701"] },
      get_meta_channel_access_token: { access_token: "page-token" },
      record_website_instagram_media_v1: { stored: 1, added: 0, removed: 0, changed: false },
      record_web_presence_instagram_v1: { written: 0, removed: 0, profile_due: due },
    });
    const profiles: (string | null)[] = [];
    const sweep = await syncInstagramCollageMedia({
      client,
      channelId: CHANNEL,
      accountId: "17841400000000000",
      graphVersion: "v25.0",
      publicUrl: PUBLIC,
      fetchImpl: (url: string, init?: RequestInit) => {
        if (url.includes("/stories?")) return Promise.resolve(Response.json({ data: [] }));
        if (url.includes("/media?")) {
          return Promise.resolve(Response.json({
            data: [{
              id: "701",
              media_type: "IMAGE",
              media_url: "https://scontent.cdninstagram.com/v/p.jpg",
              timestamp: "2026-11-30T10:00:00+0000",
              like_count: 9,
              comments_count: 1,
            }],
          }));
        }
        profiles.push(new URL(url).searchParams.get("fields"));
        assertEquals(new Headers(init?.headers).get("authorization"), "Bearer page-token");
        return Promise.resolve(Response.json({ followers_count: 1204, media_count: 88 }));
      },
    });
    assertEquals(sweep.errors, []);
    const records = calls.filter((call) => call.name === "record_web_presence_instagram_v1");
    assertEquals(profiles, due ? ["followers_count,media_count"] : []);
    assertEquals(records.length, due ? 2 : 1);
    assertEquals(records[0].args.p_live_story_ids, []);
    assertEquals((records[0].args.p_media as { likes: number }[])[0].likes, 9);
    if (due) {
      assertEquals(records[1].args, {
        p_channel_id: CHANNEL,
        p_followers: 1204,
        p_posts: 88,
      });
    }
  }
});

Deno.test("a daily record that fails says so and the collage goes on", async () => {
  const { client, calls } = fakeDatabase({
    website_instagram_media_state_v1: { tenant_id: TENANT, ids: ["801"] },
    get_meta_channel_access_token: { access_token: "page-token" },
    record_website_instagram_media_v1: { stored: 1, added: 0, removed: 0, changed: false },
    record_web_presence_instagram_v1: { profile_due: true },
  });
  const sweep = await syncInstagramCollageMedia({
    client,
    channelId: CHANNEL,
    accountId: "17841400000000000",
    graphVersion: "v25.0",
    publicUrl: PUBLIC,
    fetchImpl: (url: string) =>
      Promise.resolve(
        url.includes("/stories?") || url.includes("/media?")
          ? Response.json({ data: [] })
          : Response.json({ error: { code: 4 } }, { status: 403 }),
      ),
  });
  assertEquals(sweep.errors, ["profile_graph_4"]);
  assertEquals(sweep.stored, 1);
  assertEquals(
    calls.filter((call) => call.name === "record_website_instagram_media_v1").length,
    1,
  );
});
