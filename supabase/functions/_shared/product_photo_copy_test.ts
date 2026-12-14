import { assertEquals } from "https://deno.land/std@0.168.0/testing/asserts.ts";
import {
  downloadPhoto,
  isFetchablePhotoUrl,
  MAX_PHOTO_BYTES,
  originalPhotoCandidates,
  parseTicket,
  type PhotoCopyClient,
  type PhotoFetch,
  runProductPhotoCopy,
  sniffPhotoType,
} from "./product_photo_copy.ts";

const JOB_ID = "0b9f4c1e-2a52-4a0b-9d0e-6f7d0c5a1b11";
const TENANT_ID = "5a9e0000-0000-4000-8000-000000000001";
const PRODUCT_ID = "5a9e0000-0000-4000-8000-000000000101";
const TOKEN = "ab".repeat(32);
const THUMBNAIL = "https://cdn.example.com/kf/S1abc.jpg_220x220.jpg";
const ORIGINAL = "https://cdn.example.com/kf/S1abc.jpg";
const STORAGE = "https://project.example.supabase.co/storage/v1/object/public/vinabike-assets/";

const JPEG = new Uint8Array([0xff, 0xd8, 0xff, 0xe0, 1, 2, 3, 4, 5, 6]);
const PNG = new Uint8Array([0x89, 0x50, 0x4e, 0x47, 0x0d, 0x0a, 0x1a, 0x0a, 0]);
const HTML = new TextEncoder().encode("<!doctype html><title>no</title>");

function photoResponse(
  bytes: Uint8Array<ArrayBuffer>,
  status = 200,
  headers: Record<string, string> = {},
) {
  return new Response(bytes, { status, headers });
}

interface Recorded {
  rpc: Array<{ fn: string; args: Record<string, unknown> }>;
  uploads: Array<{ path: string; bytes: number; contentType: string; upsert: boolean }>;
}

function fakeClient(options: {
  redeem?: unknown;
  redeemError?: unknown;
  uploadError?: (path: string) => unknown;
} = {}): { client: PhotoCopyClient; recorded: Recorded } {
  const recorded: Recorded = { rpc: [], uploads: [] };
  const redeem = "redeem" in options ? options.redeem : {
    job_id: JOB_ID,
    tenant_id: TENANT_ID,
    product_id: PRODUCT_ID,
    source_url: THUMBNAIL,
  };
  const client: PhotoCopyClient = {
    rpc(fn, args) {
      recorded.rpc.push({ fn, args });
      if (fn === "redeem_product_photo_copy_v1") {
        return Promise.resolve({ data: redeem, error: options.redeemError ?? null });
      }
      return Promise.resolve({
        data: args.p_error_code ? { status: "failed" } : { status: "done", replaced: true },
        error: null,
      });
    },
    storage: {
      from(bucket) {
        assertEquals(bucket, "vinabike-assets");
        return {
          upload(path, body, uploadOptions) {
            recorded.uploads.push({
              path,
              bytes: body.length,
              contentType: uploadOptions.contentType,
              upsert: uploadOptions.upsert,
            });
            return Promise.resolve({ error: options.uploadError?.(path) ?? null });
          },
          getPublicUrl(path) {
            return { data: { publicUrl: `${STORAGE}${path}` } };
          },
        };
      },
    },
  };
  return { client, recorded };
}

function fetchFrom(routes: Record<string, () => Response>): {
  fetchFn: PhotoFetch;
  asked: string[];
} {
  const asked: string[] = [];
  const fetchFn: PhotoFetch = (url, init) => {
    asked.push(url);
    assertEquals(init?.redirect, "manual");
    const route = routes[url];
    return Promise.resolve(route ? route() : photoResponse(new Uint8Array(0), 404));
  };
  return { fetchFn, asked };
}

const smaller = (bytes: Uint8Array) => bytes.slice(0, 4);

Deno.test("a ticket is a job id and 64 hex characters, nothing else", () => {
  assertEquals(parseTicket({ job_id: JOB_ID, token: TOKEN }), { jobId: JOB_ID, token: TOKEN });
  assertEquals(parseTicket({ job_id: JOB_ID, token: "zz".repeat(32) }), null);
  assertEquals(parseTicket({ job_id: "1", token: TOKEN }), null);
  assertEquals(parseTicket([JOB_ID, TOKEN]), null);
  assertEquals(parseTicket(null), null);
});

Deno.test("the full-size photo is asked first, the saved address after", () => {
  assertEquals(originalPhotoCandidates(THUMBNAIL), [ORIGINAL, THUMBNAIL]);
  assertEquals(
    originalPhotoCandidates("https://cdn.example.com/kf/H9.png_640x640q90.png_.webp"),
    ["https://cdn.example.com/kf/H9.png", "https://cdn.example.com/kf/H9.png_640x640q90.png_.webp"],
  );
  assertEquals(originalPhotoCandidates(ORIGINAL), [ORIGINAL]);
  assertEquals(originalPhotoCandidates("not a url"), ["not a url"]);
});

Deno.test("only public web addresses are fetched", () => {
  const ok = (value: string) => isFetchablePhotoUrl(new URL(value));
  assertEquals(ok(ORIGINAL), true);
  assertEquals(ok("http://fotos.example.cl/a.jpg"), true);
  assertEquals(ok("https://localhost/a.jpg"), false);
  assertEquals(ok("https://127.0.0.1/a.jpg"), false);
  assertEquals(ok("https://[::1]/a.jpg"), false);
  assertEquals(ok("https://169.254.169.254/latest"), false);
  assertEquals(ok("https://db.internal/a.jpg"), false);
  assertEquals(ok("https://cdn.example.com:8443/a.jpg"), false);
  assertEquals(ok("https://user:pass@cdn.example.com/a.jpg"), false);
  assertEquals(ok("ftp://cdn.example.com/a.jpg"), false);
  assertEquals(ok("https://intranet/a.jpg"), false);
});

Deno.test("a photo is known by its bytes, not by what the server says", () => {
  assertEquals(sniffPhotoType(JPEG)?.extension, "jpg");
  assertEquals(sniffPhotoType(PNG)?.extension, "png");
  assertEquals(sniffPhotoType(new TextEncoder().encode("GIF89a"))?.extension, "gif");
  assertEquals(
    sniffPhotoType(new TextEncoder().encode("RIFF\u0000\u0000\u0000\u0000WEBPVP8 "))?.extension,
    "webp",
  );
  assertEquals(sniffPhotoType(HTML), null);
  assertEquals(sniffPhotoType(new TextEncoder().encode("<svg xmlns=")), null);
});

Deno.test("a redirect is followed only to another public address", async () => {
  const { fetchFn } = fetchFrom({
    [ORIGINAL]: () =>
      new Response(null, { status: 302, headers: { location: "https://img2.example.com/a.jpg" } }),
    "https://img2.example.com/a.jpg": () => photoResponse(JPEG),
  });
  const followed = await downloadPhoto(fetchFn, ORIGINAL);
  assertEquals("bytes" in followed ? followed.type.extension : followed.error, "jpg");

  const { fetchFn: toInside } = fetchFrom({
    [ORIGINAL]: () =>
      new Response(null, { status: 301, headers: { location: "http://127.0.0.1/secret" } }),
  });
  assertEquals(await downloadPhoto(toInside, ORIGINAL), { error: "url_not_allowed" });
});

Deno.test("the original format is asked without a wildcard, and with one only on a 406", async () => {
  const accepts: string[] = [];
  const negotiating: PhotoFetch = (_url, init) => {
    const accept = new Headers(init?.headers).get("accept") ?? "";
    accepts.push(accept);
    return Promise.resolve(
      accept.includes("*") ? photoResponse(PNG) : photoResponse(JPEG),
    );
  };
  const photo = await downloadPhoto(negotiating, ORIGINAL);
  assertEquals("bytes" in photo ? photo.type.extension : photo.error, "jpg");
  assertEquals(accepts.length, 1);
  assertEquals(accepts[0].includes("*"), false);

  const refusing: PhotoFetch = (_url, init) => {
    const accept = new Headers(init?.headers).get("accept") ?? "";
    return Promise.resolve(
      accept.includes("*") ? photoResponse(PNG) : photoResponse(new Uint8Array(0), 406),
    );
  };
  const fallback = await downloadPhoto(refusing, ORIGINAL);
  assertEquals("bytes" in fallback ? fallback.type.extension : fallback.error, "png");
});

Deno.test("an error page or an oversized answer is not a photo", async () => {
  const { fetchFn } = fetchFrom({
    [ORIGINAL]: () => photoResponse(HTML, 200, { "content-type": "image/jpeg" }),
    "https://cdn.example.com/big.jpg": () =>
      photoResponse(JPEG, 200, { "content-length": String(MAX_PHOTO_BYTES + 1) }),
  });
  assertEquals(await downloadPhoto(fetchFn, ORIGINAL), { error: "not_a_photo" });
  assertEquals(await downloadPhoto(fetchFn, "https://cdn.example.com/big.jpg"), {
    error: "too_large",
  });
  assertEquals(await downloadPhoto(fetchFn, "https://cdn.example.com/missing.jpg"), {
    error: "http_404",
  });
});

Deno.test("the copy keeps the original and its optimized version, in the shop's folder", async () => {
  const { client, recorded } = fakeClient();
  const { fetchFn, asked } = fetchFrom({ [ORIGINAL]: () => photoResponse(JPEG) });
  const answer = await runProductPhotoCopy({
    client,
    payload: { job_id: JOB_ID, token: TOKEN },
    fetchFn,
    optimize: smaller,
  });
  assertEquals(answer.status, 200);
  assertEquals(answer.body.ok, true);
  assertEquals(answer.body.replaced, true);
  assertEquals(asked, [ORIGINAL]);
  assertEquals(recorded.uploads.length, 2);
  const [main, optimized] = recorded.uploads;
  assertEquals(main.path.startsWith(`inventory/products/main/${TENANT_ID}/`), true);
  assertEquals(main.path.endsWith(".jpg"), true);
  assertEquals(main.contentType, "image/jpeg");
  assertEquals(main.upsert, true);
  assertEquals(optimized.path.startsWith(`inventory/products/optimized/${TENANT_ID}/`), true);
  assertEquals(optimized.path.endsWith("_optimized.jpg"), true);
  assertEquals(optimized.bytes, 4);
  const finish = recorded.rpc.find((call) => call.fn === "finish_product_photo_copy_v1")!;
  assertEquals(finish.args.p_copied_url, `${STORAGE}${main.path}`);
  assertEquals(finish.args.p_copied_optimized_url, `${STORAGE}${optimized.path}`);
  assertEquals(finish.args.p_error_code, null);
  assertEquals(finish.args.p_token, TOKEN);
});

Deno.test("the same photo always lands on the same file", async () => {
  const paths: string[] = [];
  for (let i = 0; i < 2; i++) {
    const { client, recorded } = fakeClient();
    const { fetchFn } = fetchFrom({ [ORIGINAL]: () => photoResponse(JPEG) });
    await runProductPhotoCopy({
      client,
      payload: { job_id: JOB_ID, token: TOKEN },
      fetchFn,
      optimize: smaller,
    });
    paths.push(recorded.uploads[0].path);
  }
  assertEquals(paths[0], paths[1]);
});

Deno.test("without the full-size photo, the saved one is copied", async () => {
  const { client, recorded } = fakeClient();
  const { fetchFn, asked } = fetchFrom({ [THUMBNAIL]: () => photoResponse(PNG) });
  const answer = await runProductPhotoCopy({
    client,
    payload: { job_id: JOB_ID, token: TOKEN },
    fetchFn,
    optimize: smaller,
  });
  assertEquals(answer.body.ok, true);
  assertEquals(asked, [ORIGINAL, THUMBNAIL]);
  assertEquals(recorded.uploads[0].path.endsWith(".png"), true);
  assertEquals(recorded.uploads[0].contentType, "image/png");
});

Deno.test("a photo that cannot be read is reported, and nothing is stored", async () => {
  const { client, recorded } = fakeClient();
  const { fetchFn } = fetchFrom({});
  const answer = await runProductPhotoCopy({
    client,
    payload: { job_id: JOB_ID, token: TOKEN },
    fetchFn,
    optimize: smaller,
  });
  assertEquals(answer, { status: 200, body: { ok: false, error: "http_404" } });
  assertEquals(recorded.uploads.length, 0);
  const finish = recorded.rpc.find((call) => call.fn === "finish_product_photo_copy_v1")!;
  assertEquals(finish.args.p_copied_url, null);
  assertEquals(finish.args.p_error_code, "http_404");
});

Deno.test("if the optimized version fails, the original serves both", async () => {
  const { client, recorded } = fakeClient();
  const { fetchFn } = fetchFrom({ [ORIGINAL]: () => photoResponse(JPEG) });
  const answer = await runProductPhotoCopy({
    client,
    payload: { job_id: JOB_ID, token: TOKEN },
    fetchFn,
    optimize: () => {
      throw new Error("decoder");
    },
  });
  assertEquals(answer.body.ok, true);
  assertEquals(recorded.uploads.length, 1);
  const finish = recorded.rpc.find((call) => call.fn === "finish_product_photo_copy_v1")!;
  assertEquals(finish.args.p_copied_optimized_url, null);
});

Deno.test("a photo that cut the function twice is copied without its light version", async () => {
  const shrunk: number[] = [];
  for (const attempts of [1, 2, 3]) {
    const { client, recorded } = fakeClient({
      redeem: {
        job_id: JOB_ID,
        tenant_id: TENANT_ID,
        product_id: PRODUCT_ID,
        source_url: THUMBNAIL,
        attempts,
      },
    });
    const { fetchFn } = fetchFrom({ [ORIGINAL]: () => photoResponse(JPEG) });
    const answer = await runProductPhotoCopy({
      client,
      payload: { job_id: JOB_ID, token: TOKEN },
      fetchFn,
      optimize: (bytes) => {
        shrunk.push(attempts);
        return smaller(bytes);
      },
    });
    assertEquals(answer.body.ok, true);
    const finish = recorded.rpc.find((call) => call.fn === "finish_product_photo_copy_v1")!;
    assertEquals(finish.args.p_copied_optimized_url === null, attempts === 3);
  }
  assertEquals(shrunk, [1, 2]);
});

Deno.test("a storage failure leaves the product as it was", async () => {
  const { client, recorded } = fakeClient({ uploadError: () => ({ message: "down" }) });
  const { fetchFn } = fetchFrom({ [ORIGINAL]: () => photoResponse(JPEG) });
  const answer = await runProductPhotoCopy({
    client,
    payload: { job_id: JOB_ID, token: TOKEN },
    fetchFn,
    optimize: smaller,
  });
  assertEquals(answer, { status: 502, body: { ok: false, error: "storage_failed" } });
  const finish = recorded.rpc.find((call) => call.fn === "finish_product_photo_copy_v1")!;
  assertEquals(finish.args.p_copied_url, null);
  assertEquals(finish.args.p_error_code, "storage_failed");
});

Deno.test("a wrong or spent ticket copies nothing", async () => {
  const bad = fakeClient();
  const { fetchFn, asked } = fetchFrom({ [ORIGINAL]: () => photoResponse(JPEG) });
  assertEquals(
    await runProductPhotoCopy({
      client: bad.client,
      payload: { job_id: JOB_ID },
      fetchFn,
      optimize: smaller,
    }),
    { status: 400, body: { ok: false, error: "invalid_ticket" } },
  );
  assertEquals(bad.recorded.rpc.length, 0);

  const spent = fakeClient({ redeem: null });
  assertEquals(
    await runProductPhotoCopy({
      client: spent.client,
      payload: { job_id: JOB_ID, token: TOKEN },
      fetchFn,
      optimize: smaller,
    }),
    { status: 409, body: { ok: false, error: "ticket_not_valid" } },
  );
  assertEquals(spent.recorded.rpc.map((call) => call.fn), ["redeem_product_photo_copy_v1"]);
  assertEquals(asked.length, 0);
});
