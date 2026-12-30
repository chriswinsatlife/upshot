import { createFileRoute } from "@tanstack/react-router";
import { and, eq } from "drizzle-orm";
import type { ShareAccess } from "@/lib/access.server";
import { db } from "@/db";
import { likes } from "@/db/schema";
import {
  createGuest,
  getParticipant,
  isSameOrigin,
  withShareAccess,
} from "@/lib/access.server";
import { json, optionsResponse } from "@/lib/api.server";
import { ensureSchema, getLikeCount } from "@/lib/uploads.server";

function withLikes(
  request: Request,
  id: string,
  handler: (share: ShareAccess) => Response | Promise<Response>,
) {
  return withShareAccess(request, id, async (share) => {
    if (!isSameOrigin(request)) return json({ error: "Forbidden" }, 403);
    await ensureSchema();
    return share.settings.reactions
      ? handler(share)
      : json({ error: "Likes are turned off" }, 403);
  });
}

export const Route = createFileRoute("/api/likes/$id")({
  server: {
    handlers: {
      GET: ({ params, request }) =>
        withLikes(request, params.id, async (share) => {
          const participant = await getParticipant(request, share);
          const own = participant
            ? await db.query.likes.findFirst({
                where: and(
                  eq(likes.uploadId, params.id),
                  eq(likes.viewerId, participant.sub),
                ),
              })
            : undefined;
          return json({
            count: await getLikeCount(params.id),
            liked: own !== undefined,
          });
        }),

      POST: ({ params, request }) =>
        withLikes(request, params.id, async (share) => {
          const headers = new Headers();
          let participant = await getParticipant(request, share);
          if (!participant) {
            if (!share.settings.guests) {
              return json({ error: "Sign in to like" }, 401);
            }
            const guest = await createGuest("Guest");
            participant = guest.participant;
            headers.set("set-cookie", guest.cookie);
          }
          await db
            .insert(likes)
            .values({ uploadId: params.id, viewerId: participant.sub })
            .onConflictDoNothing();
          return json(
            { count: await getLikeCount(params.id), liked: true },
            { headers },
          );
        }),

      DELETE: ({ params, request }) =>
        withLikes(request, params.id, async (share) => {
          const participant = await getParticipant(request, share);
          if (!participant) return json({ error: "Sign in to like" }, 401);
          await db
            .delete(likes)
            .where(
              and(
                eq(likes.uploadId, params.id),
                eq(likes.viewerId, participant.sub),
              ),
            );
          return json({ count: await getLikeCount(params.id), liked: false });
        }),

      OPTIONS: () => optionsResponse(),
    },
  },
});
