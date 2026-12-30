import { createFileRoute } from "@tanstack/react-router";
import { and, asc, count, eq } from "drizzle-orm";
import { z } from "zod";
import type { ShareAccess } from "@/lib/access.server";
import { db } from "@/db";
import { reactions } from "@/db/schema";
import {
  createGuest,
  getParticipant,
  isSameOrigin,
  withShareAccess,
} from "@/lib/access.server";
import { json, optionsResponse } from "@/lib/api.server";
import { isEmoji } from "@/lib/reactions";
import { ensureSchema } from "@/lib/uploads.server";

const MAX_REACTIONS_PER_UPLOAD = 1000;
const MAX_REACTIONS_PER_VIEWER = 50;

const createSchema = z.object({
  emoji: z.string().max(32).refine(isEmoji),
  timestamp: z.number().finite().nonnegative(),
});

const deleteSchema = z.object({ reactionId: z.string().min(1).max(64) });

function withReactions(
  request: Request,
  id: string,
  handler: (share: ShareAccess) => Response | Promise<Response>,
) {
  return withShareAccess(request, id, async (share) => {
    if (!isSameOrigin(request)) return json({ error: "Forbidden" }, 403);
    await ensureSchema();
    return share.settings.reactions
      ? handler(share)
      : json({ error: "Reactions are turned off" }, 403);
  });
}

export const Route = createFileRoute("/api/reactions/$id")({
  server: {
    handlers: {
      GET: ({ params, request }) =>
        withReactions(request, params.id, async () => {
          const rows = await db.query.reactions.findMany({
            where: eq(reactions.uploadId, params.id),
            orderBy: asc(reactions.timestamp),
          });
          return json({ reactions: rows });
        }),

      POST: ({ params, request }) =>
        withReactions(request, params.id, async (share) => {
          const parsed = createSchema.safeParse(
            await request.json().catch(() => null),
          );
          if (!parsed.success) return json({ error: "Invalid reaction" }, 400);

          const headers = new Headers();
          let participant = await getParticipant(request, share);
          if (!participant) {
            if (!share.settings.guests) {
              return json({ error: "Sign in to react" }, 401);
            }
            const guest = await createGuest("Guest");
            participant = guest.participant;
            headers.set("set-cookie", guest.cookie);
          }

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
                  eq(reactions.viewerId, participant.sub),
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
            viewerId: participant.sub,
            authorName: participant.name,
            authorAvatar: participant.avatar,
            emoji: parsed.data.emoji,
            timestamp: Math.min(
              parsed.data.timestamp,
              share.upload.duration ?? parsed.data.timestamp,
            ),
          });
          const stored = await db.query.reactions.findFirst({
            where: eq(reactions.id, id),
          });
          return json(
            { reaction: stored, participant },
            { status: 201, headers },
          );
        }),

      DELETE: ({ params, request }) =>
        withReactions(request, params.id, async (share) => {
          const parsed = deleteSchema.safeParse(
            await request.json().catch(() => null),
          );
          if (!parsed.success) return json({ error: "Invalid delete" }, 400);
          const participant = await getParticipant(request, share);
          if (!participant) return json({ error: "Sign in to react" }, 401);

          const result = await db
            .delete(reactions)
            .where(
              and(
                eq(reactions.id, parsed.data.reactionId),
                eq(reactions.uploadId, params.id),
                share.isOwner
                  ? undefined
                  : eq(reactions.viewerId, participant.sub),
              ),
            );
          return result.meta.changes === 0
            ? json({ error: "Reaction not found" }, 404)
            : json({ deleted: true });
        }),

      OPTIONS: () => optionsResponse(),
    },
  },
});
