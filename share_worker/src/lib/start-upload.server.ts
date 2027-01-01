import { env } from "cloudflare:workers";
import { json, protectedApi } from "@/lib/api.server";
import { createShareId, isVideoContentType } from "@/lib/uploads.server";

function numberHeader(headers: Headers, name: string) {
  const value = headers.get(name);
  const number = value ? Number(value) : NaN;
  return Number.isFinite(number) && number >= 0 ? number : null;
}

export function startUpload(request: Request, isPrivate: boolean) {
  return protectedApi(request, env.UPLOAD_TOKEN, async () => {
    const headers = request.headers;
    const accessHash = headers.get("x-access-hash");
    if (
      isPrivate
        ? !accessHash || !/^[a-f0-9]{64}$/.test(accessHash)
        : accessHash !== null
    ) {
      return json({ error: "Invalid access settings" }, 400);
    }
    const filename = headers.get("x-filename");
    if (!filename) return json({ error: "X-Filename header is required" }, 400);
    const contentType =
      headers.get("content-type") || "application/octet-stream";
    let title: string | null;
    try {
      title =
        decodeURIComponent(headers.get("x-title") || "")
          .trim()
          .slice(0, 200) || null;
    } catch {
      return json({ error: "Invalid X-Title encoding" }, 400);
    }
    const metadata = {
      accessHash,
      filename,
      contentType,
      width: numberHeader(headers, "x-width"),
      height: numberHeader(headers, "x-height"),
      duration: numberHeader(headers, "x-duration"),
      mediaType:
        headers.get("x-media-type") ||
        (isVideoContentType(contentType) ? "video" : "image"),
      title,
      socialEnabled: !["false", "0"].includes(
        headers.get("x-social-enabled") || "",
      ),
    };
    const id = isPrivate
      ? crypto.randomUUID().replaceAll("-", "")
      : createShareId();
    const key = `uploads/${id}/${filename}`;
    const upload = await env.BUCKET.createMultipartUpload(key, {
      httpMetadata: { contentType },
      customMetadata: {
        originalName: filename,
        uploadMetadata: JSON.stringify(metadata),
      },
    });
    return json({ id, key, uploadId: upload.uploadId }, 201);
  });
}
