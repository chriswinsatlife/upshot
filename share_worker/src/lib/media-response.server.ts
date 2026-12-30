import { env } from "cloudflare:workers";
import type { Upload } from "@/db/schema";
import { cacheHeader } from "@/lib/access.server";
import { withCors } from "@/lib/api.server";

interface ByteRange {
  offset: number;
  length: number;
}

function parseRange(header: string, size: number): ByteRange | null {
  const match = /^bytes=(\d*)-(\d*)$/.exec(header.trim());
  if (!match) return null;
  const [, startRaw, endRaw] = match;

  if (startRaw === "") {
    const length = Math.min(Number(endRaw), size);
    return length > 0 ? { offset: size - length, length } : null;
  }

  const offset = Number(startRaw);
  if (offset >= size) return null;
  const end = endRaw === "" ? size - 1 : Math.min(Number(endRaw), size - 1);
  return end < offset ? null : { offset, length: end - offset + 1 };
}

function notFound(): Response {
  return withCors(new Response("Not found", { status: 404 }));
}

export async function serveFile(
  request: Request,
  upload: Upload,
  key: string | null,
  contentType: string,
): Promise<Response> {
  if (!key) return notFound();
  const head = await env.BUCKET.head(key);
  if (!head) return notFound();

  const rangeHeader = request.headers.get("range");
  const range = rangeHeader ? parseRange(rangeHeader, head.size) : null;
  const object = await env.BUCKET.get(key, range ? { range } : undefined);
  if (!object) return notFound();

  const headers = new Headers({
    "content-type": contentType,
    "cache-control": cacheHeader(upload),
    etag: object.httpEtag,
    "accept-ranges": "bytes",
    "x-robots-tag": "noindex",
    "content-length": String(range?.length ?? head.size),
  });
  if (!range) return withCors(new Response(object.body, { headers }));

  headers.set(
    "content-range",
    `bytes ${range.offset}-${range.offset + range.length - 1}/${head.size}`,
  );
  return withCors(new Response(object.body, { status: 206, headers }));
}
