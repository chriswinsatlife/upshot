import { createFileRoute } from "@tanstack/react-router";
import { and, asc, count, eq } from "drizzle-orm";
import { z } from "zod";
import { db } from "@/db";
import { reactions } from "@/db/schema";
import { json, optionsResponse } from "@/lib/api.server";
import { getSessionUser } from "@/lib/auth.server";
import { ALLOWED_REACTIONS } from "@/lib/reactions";
import { ensureSchema, getUploadById } from "@/lib/uploads.server";

const MAX_REACTIONS_PER_UPLOAD = 1000;
const MAX_REACTIONS_PER_VIEWER = 50;

const createSchema = z.object({
  emoji: z.string().refine((value) => ALLOWED_REACTIONS.has(value)),
  timestamp: z.number().finite().nonnegative(),
});

const deleteSchema = z.object({
  reactionId: z.string().min(1).max(64),
});

/**
 * Emoji reactions pinned to a moment in a recording. Same trust model as
 * comments: the session cookie is the only identity source, and the
 * upload's socialEnabled switch turns reactions off along with comments.
 */
export const Route = createFileRoute("/api/reactions/$id")({
  server: {
    handlers: {
      GET: async ({ params }) => {
        await ensureSchema();
        const upload = await getUploadById(params.id);
        if (!upload) return json({ error: "Upload not found" }, 404);
        if (!upload.socialEnabled) {
          return json(
            { error: "Reactions are turned off for this upload" },
            403,
          );
        }

        const rows = await db.query.reactions.findMany({
          where: eq(reactions.uploadId, params.id),
          orderBy: asc(reactions.timestamp),
        });
        return json({ reactions: rows });
      },

      POST: async ({ params, request }) => {
        await ensureSchema();
        const upload = await getUploadById(params.id);
        if (!upload) return json({ error: "Upload not found" }, 404);
        if (!upload.socialEnabled) {
          return json(
            { error: "Reactions are turned off for this upload" },
            403,
          );
        }
        if (upload.mediaType !== "video") {
          return json({ error: "Reactions need a recording" }, 400);
        }

        const user = await getSessionUser(request);
        if (!user) return json({ error: "Sign in to react" }, 401);

        const parsed = createSchema.safeParse(
          await request.json().catch(() => null),
        );
        if (!parsed.success) return json({ error: "Invalid reaction" }, 400);

        const [[{ total }], [{ own }]] = await Promise.all([
          db
            .select({ total: count() })
            .from(reactions)
            .where(eq(reactions.uploadId, params.id)),
          db
            .select({ own: count() })
            .from(reactions)
            .where(
              and(
                eq(reactions.uploadId, params.id),
                eq(reactions.viewerId, user.sub),
              ),
            ),
        ]);
        if (
          total >= MAX_REACTIONS_PER_UPLOAD ||
          own >= MAX_REACTIONS_PER_VIEWER
        ) {
          return json({ error: "Reaction limit reached" }, 429);
        }

        const id = crypto.randomUUID();
        await db.insert(reactions).values({
          id,
          uploadId: params.id,
          viewerId: user.sub,
          authorName: user.name,
          authorAvatar: user.avatar,
          emoji: parsed.data.emoji,
          timestamp: Math.min(
            parsed.data.timestamp,
            upload.duration ?? parsed.data.timestamp,
          ),
        });
        const stored = await db.query.reactions.findFirst({
          where: eq(reactions.id, id),
        });
        return json({ reaction: stored }, 201);
      },

      DELETE: async ({ params, request }) => {
        await ensureSchema();
        const parsed = deleteSchema.safeParse(
          await request.json().catch(() => null),
        );
        if (!parsed.success) return json({ error: "Invalid delete" }, 400);

        const user = await getSessionUser(request);
        if (!user) return json({ error: "Sign in to react" }, 401);

        const result = await db
          .delete(reactions)
          .where(
            and(
              eq(reactions.id, parsed.data.reactionId),
              eq(reactions.uploadId, params.id),
              eq(reactions.viewerId, user.sub),
            ),
          );
        if (result.meta.changes === 0) {
          return json({ error: "Reaction not found" }, 404);
        }
        return json({ deleted: true });
      },

      OPTIONS: () => optionsResponse(),
    },
  },
});
