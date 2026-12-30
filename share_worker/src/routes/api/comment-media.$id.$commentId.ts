import { createFileRoute } from "@tanstack/react-router";
import { and, eq } from "drizzle-orm";
import { env } from "cloudflare:workers";
import { db } from "@/db";
import { comments } from "@/db/schema";
import { withShareAccess } from "@/lib/access.server";
import { json, optionsResponse } from "@/lib/api.server";
import { serveFile } from "@/lib/media-response.server";

export const Route = createFileRoute("/api/comment-media/$id/$commentId")({
  server: {
    handlers: {
      GET: ({ params, request }) =>
        withShareAccess(request, params.id, async ({ upload, settings }) => {
          const comment = settings.comments
            ? await db.query.comments.findFirst({
                where: and(
                  eq(comments.id, params.commentId),
                  eq(comments.uploadId, params.id),
                ),
              })
            : undefined;
          const head = comment?.mediaKey
            ? await env.BUCKET.head(comment.mediaKey)
            : null;
          if (!comment?.mediaKey || !head) {
            return json({ error: "Recording not found" }, 404);
          }
          return serveFile(
            request,
            upload,
            comment.mediaKey,
            head.httpMetadata?.contentType ?? "application/octet-stream",
          );
        }),
      OPTIONS: () => optionsResponse(),
    },
  },
});
