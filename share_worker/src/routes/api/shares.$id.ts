import { createFileRoute } from "@tanstack/react-router";
import { eq } from "drizzle-orm";
import { env } from "cloudflare:workers";
import { z } from "zod";
import { db } from "@/db";
import { uploads } from "@/db/schema";
import { hashPassword, settingsFor, withOwner } from "@/lib/access.server";
import { json, optionsResponse } from "@/lib/api.server";
import { chaptersSchema, parseChapters } from "@/lib/chapters";
import { ACCESS_LEVELS, shareSettingsSchema } from "@/lib/share-settings";
import {
  deleteUpload,
  ensureSchema,
  getTranscript,
  getUploadById,
} from "@/lib/uploads.server";

const updateSchema = z.object({
  title: z.string().trim().min(1).max(200).optional(),
  summary: z.string().trim().max(2000).optional(),
  chapters: chaptersSchema.optional(),
  access: z.enum(ACCESS_LEVELS).optional(),
  password: z.string().min(4).max(200).optional(),
  settings: shareSettingsSchema.partial().optional(),
  cue: z
    .object({
      index: z.number().int().nonnegative(),
      text: z.string().trim().min(1).max(2000),
    })
    .optional(),
});

export const Route = createFileRoute("/api/shares/$id")({
  server: {
    handlers: {
      PATCH: ({ params, request }) =>
        withOwner(request, async () => {
          await ensureSchema();
          const upload = await getUploadById(params.id);
          if (!upload) return json({ error: "Upload not found" }, 404);
          const parsed = updateSchema.safeParse(
            await request.json().catch(() => null),
          );
          if (!parsed.success) return json({ error: "Invalid change" }, 400);

          const { title, summary, chapters, access, password, settings, cue } =
            parsed.data;
          if (access === "password" && !password && !upload.passwordHash) {
            return json({ error: "Enter a password" }, 400);
          }

          if (cue) {
            const transcript = await getTranscript(upload);
            const line = transcript?.cues.at(cue.index);
            if (!transcript || !line || !upload.transcriptKey) {
              return json({ error: "Transcript line not found" }, 404);
            }
            line.text = cue.text;
            const words = transcript.words?.filter(
              (word) => word.end <= line.start || word.start >= line.end,
            );
            await env.BUCKET.put(
              upload.transcriptKey,
              JSON.stringify({ cues: transcript.cues, words }),
              { httpMetadata: { contentType: "application/json" } },
            );
          }

          const changes: Partial<typeof uploads.$inferInsert> = {};
          if (title !== undefined) changes.title = title;
          if (summary !== undefined) changes.summary = summary || null;
          if (chapters) changes.chapters = JSON.stringify(chapters);
          if (access) changes.access = access;
          if (password) changes.passwordHash = await hashPassword(password);
          if (settings) {
            changes.settings = JSON.stringify({
              ...settingsFor(upload),
              ...settings,
            });
          }
          if (Object.keys(changes).length > 0) {
            await db
              .update(uploads)
              .set(changes)
              .where(eq(uploads.id, upload.id));
          }
          // Enabling a section must also hydrate a page loaded while it was off.
          const visible = {
            ...(settings?.summary !== undefined && {
              summary: settings.summary
                ? summary === undefined
                  ? upload.summary
                  : summary || null
                : null,
            }),
            ...(settings?.chapters !== undefined && {
              chapters: settings.chapters
                ? parseChapters(
                    changes.chapters ?? upload.chapters,
                    upload.duration,
                  )
                : [],
            }),
            ...(settings?.transcript !== undefined && {
              transcript: settings.transcript
                ? await getTranscript(upload)
                : null,
            }),
          };
          return json({ saved: true, visible });
        }),

      DELETE: ({ params, request }) =>
        withOwner(request, async () => {
          await ensureSchema();
          const upload = await getUploadById(params.id);
          if (!upload) return json({ error: "Upload not found" }, 404);
          await deleteUpload(upload);
          return json({ deleted: true });
        }),

      OPTIONS: () => optionsResponse(),
    },
  },
});
