import { createFileRoute } from "@tanstack/react-router";
import { downloadZip } from "client-zip";
import { env } from "cloudflare:workers";
import type { ShareAccess } from "@/lib/access.server";
import { withShareAccess } from "@/lib/access.server";
import { json, optionsResponse } from "@/lib/api.server";
import { parseChapters } from "@/lib/chapters";
import { formatDuration } from "@/lib/format";
import {
  transcriptToSrt,
  transcriptToText,
  transcriptToVtt,
} from "@/lib/transcript";
import { getTranscript } from "@/lib/uploads.server";

interface DownloadFile {
  name: string;
  type: string;
  body: string | ReadableStream;
  size?: number;
}

const ZIP_KINDS = ["original", "audio", "vtt", "srt", "txt", "summary"];

const TRANSCRIPT_FORMATS = {
  vtt: { type: "text/vtt; charset=utf-8", convert: transcriptToVtt },
  srt: {
    type: "application/x-subrip; charset=utf-8",
    convert: transcriptToSrt,
  },
  txt: { type: "text/plain; charset=utf-8", convert: transcriptToText },
};

function baseName({ upload }: ShareAccess): string {
  const title = upload.title?.trim() || upload.filename.replace(/\.[^.]+$/, "");
  return title.replace(/[\\/:*?"<>|\p{Cc}]+/gu, " ").trim() || "Recording";
}

async function storedFile(
  key: string | null,
  name: string,
  type: string,
): Promise<DownloadFile | null> {
  const object = key ? await env.BUCKET.get(key) : null;
  return object ? { name, type, body: object.body, size: object.size } : null;
}

async function fileFor(
  kind: string,
  share: ShareAccess,
): Promise<DownloadFile | null> {
  const { upload, settings } = share;
  const name = baseName(share);
  if (kind === "original") {
    const extension = /\.[a-z0-9]+$/i.exec(upload.filename)?.[0] ?? "";
    return storedFile(
      upload.r2Key,
      `${name}${extension.toLowerCase()}`,
      upload.contentType,
    );
  }
  if (kind === "audio") {
    return storedFile(upload.audioKey, `${name}.m4a`, "audio/mp4");
  }
  if (kind === "summary") {
    if (!settings.summary || !upload.summary) return null;
    const marks = settings.chapters
      ? parseChapters(upload.chapters, upload.duration)
      : [];
    const chapters = marks.map(
      (mark) => `${formatDuration(mark.start)} ${mark.title}`,
    );
    return {
      name: `${name} summary.txt`,
      type: "text/plain; charset=utf-8",
      body: `${[upload.summary, chapters.join("\n")].filter(Boolean).join("\n\n")}\n`,
    };
  }
  if (kind !== "vtt" && kind !== "srt" && kind !== "txt") return null;
  const transcript = settings.transcript ? await getTranscript(upload) : null;
  if (!transcript) return null;
  const format = TRANSCRIPT_FORMATS[kind];
  return {
    name: `${name}.${kind}`,
    type: format.type,
    body: format.convert(transcript),
  };
}

function attachmentHeaders(name: string, type: string, size?: number) {
  const plain = name.replace(/[^\x20-\x7e]|["\\]/g, "_");
  return {
    "content-type": type,
    "content-disposition": `attachment; filename="${plain}"; filename*=UTF-8''${encodeURIComponent(name)}`,
    "cache-control": "private, no-store",
    ...(size === undefined ? {} : { "content-length": String(size) }),
  };
}

export const Route = createFileRoute("/api/download/$id/$kind")({
  server: {
    handlers: {
      GET: ({ params, request }) =>
        withShareAccess(request, params.id, async (share) => {
          if (!share.settings.downloads && !share.isOwner) {
            return json({ error: "Downloads are turned off" }, 403);
          }
          if (params.kind === "zip") {
            const files = await Promise.all(
              ZIP_KINDS.map((kind) => fileFor(kind, share)),
            );
            const zip = downloadZip(
              files
                .filter((file) => file !== null)
                .map((file) => ({ name: file.name, input: file.body })),
            );
            return new Response(zip.body, {
              headers: attachmentHeaders(
                `${baseName(share)}.zip`,
                "application/zip",
              ),
            });
          }
          const file = await fileFor(params.kind, share);
          if (!file) return json({ error: "Not available" }, 404);
          return new Response(file.body, {
            headers: attachmentHeaders(file.name, file.type, file.size),
          });
        }),
      OPTIONS: () => optionsResponse(),
    },
  },
});
