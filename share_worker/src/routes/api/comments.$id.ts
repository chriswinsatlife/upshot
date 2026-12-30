import { createFileRoute } from "@tanstack/react-router";
import { and, asc, count, eq, inArray, or } from "drizzle-orm";
import { env } from "cloudflare:workers";
import { z } from "zod";
import type { Participant, ShareAccess } from "@/lib/access.server";
import { db } from "@/db";
import { comments } from "@/db/schema";
import {
  createGuest,
  getParticipant,
  isRateLimited,
  isSameOrigin,
  withShareAccess,
} from "@/lib/access.server";
import { json, optionsResponse } from "@/lib/api.server";
import { ensureSchema } from "@/lib/uploads.server";

const MAX_COMMENTS_PER_UPLOAD = 500;
const MAX_MEDIA_BYTES = 60 * 1024 * 1024;
const MEDIA_TYPES = ["audio", "video"] as const;

const createSchema = z.object({
  text: z.string().trim().max(2000).default(""),
  timestamp: z.number().finite().nonnegative().nullable().default(null),
  parentId: z.string().max(64).nullable().default(null),
  guestName: z.string().trim().min(1).max(60).optional(),
  mediaType: z.enum(MEDIA_TYPES).optional(),
  mediaDuration: z.number().finite().nonnegative().optional(),
});

const updateSchema = z.object({
  commentId: z.string().min(1).max(64),
  text: z.string().trim().min(1).max(2000),
});

const deleteSchema = z.object({ commentId: z.string().min(1).max(64) });

async function readComment(request: Request) {
  const isForm = request.headers
    .get("content-type")
    ?.startsWith("multipart/form-data");
  if (!isForm) {
    return {
      parsed: createSchema.safeParse(await request.json().catch(() => null)),
      file: null,
    };
  }
  const form = await request.formData();
  const file = form.get("file");
  let fields: unknown = null;
  try {
    fields = JSON.parse(String(form.get("comment")));
  } catch {
    fields = null;
  }
  return {
    parsed: createSchema.safeParse(fields),
    file: file instanceof File && file.size > 0 ? file : null,
  };
}

function withComments(
  request: Request,
  id: string,
  handler: (share: ShareAccess) => Response | Promise<Response>,
) {
  return withShareAccess(request, id, async (share) => {
    if (!isSameOrigin(request)) return json({ error: "Forbidden" }, 403);
    await ensureSchema();
    return share.settings.comments
      ? handler(share)
      : json({ error: "Comments are turned off" }, 403);
  });
}

function ownComment(
  commentId: string,
  uploadId: string,
  participant: Participant,
  isOwner: boolean,
) {
  return and(
    eq(comments.id, commentId),
    eq(comments.uploadId, uploadId),
    isOwner ? undefined : eq(comments.viewerId, participant.sub),
  );
}

export const Route = createFileRoute("/api/comments/$id")({
  server: {
    handlers: {
      GET: ({ params, request }) =>
        withComments(request, params.id, async () => {
          const rows = await db.query.comments.findMany({
            where: eq(comments.uploadId, params.id),
            orderBy: asc(comments.createdAt),
          });
          return json({ comments: rows });
        }),

      POST: ({ params, request }) =>
        withComments(request, params.id, async (share) => {
          if (await isRateLimited(request, "comment", 40)) {
            return json({ error: "Too many comments. Try again later." }, 429);
          }
          const { parsed, file } = await readComment(request);
          if (!parsed.success || (!parsed.data.text && !file)) {
            return json({ error: "Invalid comment" }, 400);
          }
          const input = parsed.data;
          if (file && (!input.mediaType || file.size > MAX_MEDIA_BYTES)) {
            return json({ error: "The recording is too large" }, 413);
          }

          const headers = new Headers();
          let participant = await getParticipant(request, share);
          if (!participant) {
            if (!share.settings.guests) {
              return json({ error: "Sign in to comment" }, 401);
            }
            if (!input.guestName) {
              return json({ error: "Enter a name" }, 400);
            }
            const guest = await createGuest(input.guestName);
            participant = guest.participant;
            headers.set("set-cookie", guest.cookie);
          }

          const [{ total }] = await db
            .select({ total: count() })
            .from(comments)
            .where(eq(comments.uploadId, params.id));
          if (total >= MAX_COMMENTS_PER_UPLOAD) {
            return json({ error: "Comment limit reached" }, 429);
          }

          const parent = input.parentId
            ? await db.query.comments.findFirst({
                where: and(
                  eq(comments.id, input.parentId),
                  eq(comments.uploadId, params.id),
                ),
              })
            : null;
          if (input.parentId && !parent) {
            return json({ error: "Comment not found" }, 404);
          }

          const id = crypto.randomUUID();
          const mediaKey = file ? `uploads/${params.id}/comments/${id}` : null;
          if (file && mediaKey) {
            const type = file.type.startsWith(`${input.mediaType}/`)
              ? file.type
              : `${input.mediaType}/webm`;
            await env.BUCKET.put(mediaKey, file.stream(), {
              httpMetadata: { contentType: type },
            });
          }
          await db.insert(comments).values({
            id,
            uploadId: params.id,
            viewerId: participant.sub,
            authorName: participant.name,
            authorAvatar: participant.avatar,
            text: input.text,
            timestamp: parent ? null : input.timestamp,
            parentId: parent ? (parent.parentId ?? parent.id) : null,
            mediaKey,
            mediaType: file ? input.mediaType : null,
            mediaDuration: file ? input.mediaDuration : null,
          });
          const stored = await db.query.comments.findFirst({
            where: eq(comments.id, id),
          });
          return json(
            { comment: stored, participant },
            { status: 201, headers },
          );
        }),

      PATCH: ({ params, request }) =>
        withComments(request, params.id, async (share) => {
          const parsed = updateSchema.safeParse(
            await request.json().catch(() => null),
          );
          if (!parsed.success) return json({ error: "Invalid edit" }, 400);
          const participant = await getParticipant(request, share);
          if (!participant) return json({ error: "Sign in to comment" }, 401);

          const result = await db
            .update(comments)
            .set({ text: parsed.data.text })
            .where(
              ownComment(parsed.data.commentId, params.id, participant, false),
            );
          if (result.meta.changes === 0) {
            return json({ error: "Comment not found" }, 404);
          }
          const stored = await db.query.comments.findFirst({
            where: eq(comments.id, parsed.data.commentId),
          });
          return json({ comment: stored });
        }),

      DELETE: ({ params, request }) =>
        withComments(request, params.id, async (share) => {
          const parsed = deleteSchema.safeParse(
            await request.json().catch(() => null),
          );
          if (!parsed.success) return json({ error: "Invalid delete" }, 400);
          const participant = await getParticipant(request, share);
          if (!participant) return json({ error: "Sign in to comment" }, 401);

          const { commentId } = parsed.data;
          const comment = await db.query.comments.findFirst({
            where: ownComment(commentId, params.id, participant, share.isOwner),
          });
          if (!comment) return json({ error: "Comment not found" }, 404);

          const removed = await db.query.comments.findMany({
            where: and(
              eq(comments.uploadId, params.id),
              or(eq(comments.id, commentId), eq(comments.parentId, commentId)),
            ),
          });
          const keys = removed.flatMap((row) => row.mediaKey ?? []);
          if (keys.length > 0) await env.BUCKET.delete(keys);
          const ids = removed.map((row) => row.id);
          for (let start = 0; start < ids.length; start += 50) {
            await db
              .delete(comments)
              .where(inArray(comments.id, ids.slice(start, start + 50)));
          }
          return json({ deleted: ids });
        }),

      OPTIONS: () => optionsResponse(),
    },
  },
});
