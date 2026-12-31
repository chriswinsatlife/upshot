import { createFileRoute } from "@tanstack/react-router";
import { env } from "cloudflare:workers";
import { eq } from "drizzle-orm";
import { db } from "@/db";
import { uploads } from "@/db/schema";
import { json, optionsResponse, protectedApi } from "@/lib/api.server";
import { chaptersSchema } from "@/lib/chapters";
import { parseStoryboardMeta } from "@/lib/storyboard";
import { parseTranscript } from "@/lib/transcript";
import { ensureSchema, getUploadById } from "@/lib/uploads.server";

const MAX_POSTER_BYTES = 5 * 1024 * 1024;
const MAX_TRANSCRIPT_BYTES = 2 * 1024 * 1024;
const MAX_STORYBOARD_BYTES = 12 * 1024 * 1024;
const MAX_AUDIO_BYTES = 90 * 1024 * 1024;
const MAX_TITLE_LENGTH = 200;
const MAX_SUMMARY_LENGTH = 2000;

export const Route = createFileRoute("/api/assets/$id")({
  server: {
    handlers: {
      POST: async ({ params, request }) =>
        protectedApi(request, env.UPLOAD_TOKEN, async () => {
          await ensureSchema();

          const upload = await getUploadById(params.id);
          if (!upload) {
            return json({ error: "Upload not found" }, 404);
          }

          const formData = await request.formData();
          const updates: Partial<typeof uploads.$inferInsert> = {};
          const stored: Array<string> = [];

          const poster = formData.get("poster");
          if (poster instanceof File && poster.size > 0) {
            if (poster.size > MAX_POSTER_BYTES) {
              return json({ error: "Poster too large" }, 413);
            }
            const posterKey = `uploads/${upload.id}/poster.jpg`;
            await env.BUCKET.put(posterKey, poster.stream(), {
              httpMetadata: { contentType: poster.type || "image/jpeg" },
            });
            updates.posterKey = posterKey;
            stored.push("poster");
          }

          const audio = formData.get("audio");
          if (audio instanceof File && audio.size > 0) {
            if (audio.size > MAX_AUDIO_BYTES) {
              return json({ error: "Audio too large" }, 413);
            }
            const audioKey = `uploads/${upload.id}/audio.m4a`;
            await env.BUCKET.put(audioKey, audio.stream(), {
              httpMetadata: { contentType: "audio/mp4" },
            });
            updates.audioKey = audioKey;
            stored.push("audio");
          }

          const transcriptEntry = formData.get("transcript");
          if (transcriptEntry !== null) {
            const rawText =
              transcriptEntry instanceof File
                ? await transcriptEntry.text()
                : transcriptEntry;
            if (rawText.length > MAX_TRANSCRIPT_BYTES) {
              return json({ error: "Transcript too large" }, 413);
            }
            let parsed: unknown;
            try {
              parsed = JSON.parse(rawText);
            } catch {
              return json({ error: "Transcript is not valid JSON" }, 400);
            }
            const transcript = parseTranscript(parsed);
            if (!transcript) {
              return json({ error: "Transcript has no usable cues" }, 400);
            }
            const transcriptKey = `uploads/${upload.id}/transcript.json`;
            await env.BUCKET.put(transcriptKey, JSON.stringify(transcript), {
              httpMetadata: { contentType: "application/json" },
            });
            updates.transcriptKey = transcriptKey;
            stored.push("transcript");
          }

          const storyboard = formData.get("storyboard");
          const storyboardMetaRaw = formData.get("storyboard_meta");
          if (storyboard instanceof File && storyboard.size > 0) {
            if (storyboard.size > MAX_STORYBOARD_BYTES) {
              return json({ error: "Storyboard too large" }, 413);
            }
            if (typeof storyboardMetaRaw !== "string") {
              return json({ error: "storyboard_meta is required" }, 400);
            }
            let parsedMeta: unknown;
            try {
              parsedMeta = JSON.parse(storyboardMetaRaw);
            } catch {
              return json({ error: "storyboard_meta is not valid JSON" }, 400);
            }
            const meta = parseStoryboardMeta(parsedMeta);
            if (!meta) {
              return json({ error: "storyboard_meta is incomplete" }, 400);
            }
            const storyboardKey = `uploads/${upload.id}/storyboard.jpg`;
            await env.BUCKET.put(storyboardKey, storyboard.stream(), {
              httpMetadata: { contentType: storyboard.type || "image/jpeg" },
            });
            updates.storyboardKey = storyboardKey;
            updates.storyboardMeta = JSON.stringify(meta);
            stored.push("storyboard");
          }

          const title = formData.get("title");
          if (typeof title === "string" && title.trim().length > 0) {
            updates.title = title.trim().slice(0, MAX_TITLE_LENGTH);
            stored.push("title");
          }

          const summary = formData.get("summary");
          if (typeof summary === "string" && summary.trim().length > 0) {
            updates.summary = summary.trim().slice(0, MAX_SUMMARY_LENGTH);
            stored.push("summary");
          }

          const chapters = formData.get("chapters");
          if (typeof chapters === "string" && chapters.length > 0) {
            try {
              const parsed: unknown = JSON.parse(chapters);
              if (!Array.isArray(parsed))
                return json({ error: "Chapters must be a list" }, 400);
              // The page accepts at most 100 markers. Ignore malformed marks
              // individually instead of leaving an unreadable list in storage.
              const marks = parsed
                .flatMap((entry: unknown) => {
                  const result = chaptersSchema.element.safeParse(
                    typeof entry === "object" &&
                      entry &&
                      "title" in entry &&
                      typeof entry.title === "string"
                      ? { ...entry, title: entry.title.trim().slice(0, 200) }
                      : entry,
                  );
                  return result.success ? [result.data] : [];
                })
                .sort((a, b) => a.start - b.start)
                .slice(0, 100);
              if (parsed.length && !marks.length)
                return json({ error: "No usable chapters" }, 400);
              updates.chapters = JSON.stringify(marks);
              stored.push("chapters");
            } catch {
              return json({ error: "Chapters is not valid JSON" }, 400);
            }
          }

          if (Object.keys(updates).length > 0) {
            await db
              .update(uploads)
              .set(updates)
              .where(eq(uploads.id, upload.id));
          }

          return json({ id: upload.id, stored }, 200);
        }),

      OPTIONS: () => optionsResponse(),
    },
  },
});
