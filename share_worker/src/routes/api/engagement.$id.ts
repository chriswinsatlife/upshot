import { createFileRoute } from "@tanstack/react-router";
import { env } from "cloudflare:workers";
import { z } from "zod";
import { withShareAccess } from "@/lib/access.server";
import { json, optionsResponse } from "@/lib/api.server";
import { videoAction } from "@/lib/engagement.server";

const progress = z.object({
  session: z.string().uuid(),
  watched: z.number().int().min(0).max(100),
  clicked: z.boolean(),
});

export const Route = createFileRoute("/api/engagement/$id")({
  server: {
    handlers: {
      GET: ({ request, params: { id } }) =>
        withShareAccess(request, id, async ({ upload }) => {
          if (upload.mediaType !== "video") return json(null, 404);
          return json(await videoAction(id));
        }),
      POST: ({ request, params: { id } }) =>
        withShareAccess(request, id, async ({ upload, isOwner }) => {
          if (upload.mediaType !== "video") return json(null, 404);
          if (isOwner) return json({ ok: true });
          if (
            !request.headers.get("content-type")?.startsWith("application/json")
          )
            return json(null, 415);
          const body = progress.safeParse(
            await request.json().catch(() => null),
          );
          if (!body.success) return json(null, 400);
          const { session, watched, clicked } = body.data;
          if (watched > 0 || clicked) {
            // Late beacons must not lower progress or double count a click.
            // Removing an action while a page is open must not discard play time.
            const countClick = clicked && (await videoAction(id)) !== null;
            if (watched > 0 || countClick) {
              await env.DB.prepare(
                `INSERT INTO watch_sessions (upload_id, session_id, watched, clicked)
                VALUES (?, ?, ?, ?) ON CONFLICT(upload_id, session_id) DO UPDATE SET
                watched = max(watched, excluded.watched), clicked = max(clicked, excluded.clicked)`,
              )
                .bind(id, session, watched, Number(countClick))
                .run();
            }
          }
          return json({ ok: true });
        }),
      OPTIONS: () => optionsResponse(),
    },
  },
});
