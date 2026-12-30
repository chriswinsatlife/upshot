import { createFileRoute } from "@tanstack/react-router";
import { and, eq, sql } from "drizzle-orm";
import { z } from "zod";
import type { Participant } from "@/lib/access.server";
import { db } from "@/db";
import { uploads, viewEvents } from "@/db/schema";
import {
  getParticipant,
  isRateLimited,
  withShareAccess,
} from "@/lib/access.server";
import { json, optionsResponse } from "@/lib/api.server";
import { ensureSchema } from "@/lib/uploads.server";

const visitSchema = z.object({
  referrer: z.string().max(2048).nullable().optional(),
});

const progressSchema = z.object({
  viewId: z.string().uuid(),
  watched: z.number().finite().nonnegative().max(1_000_000),
  furthest: z.number().finite().min(0).max(1),
});

const DEVICES: Array<[pattern: RegExp, label: string]> = [
  [/iPhone/i, "iPhone"],
  [/iPad/i, "iPad"],
  [/Android.*Mobile/i, "Android phone"],
  [/Android/i, "Android tablet"],
  [/Macintosh/i, "Mac"],
  [/Windows/i, "Windows"],
  [/CrOS/i, "ChromeOS"],
  [/Linux/i, "Linux"],
];

function deviceFrom(userAgent: string | null): string | null {
  if (!userAgent) return null;
  return DEVICES.find(([pattern]) => pattern.test(userAgent))?.[1] ?? "Other";
}

function identityOf(viewer: Participant | null) {
  return viewer
    ? {
        viewerId: viewer.sub,
        viewerName: viewer.name,
        viewerAvatar: viewer.avatar,
      }
    : {};
}

export const Route = createFileRoute("/api/view/$id")({
  server: {
    handlers: {
      POST: ({ params, request }) =>
        withShareAccess(request, params.id, async (share) => {
          await ensureSchema();
          if (share.isOwner) return json({ viewId: null });
          if (await isRateLimited(request, `view:${params.id}`, 30)) {
            return json({ viewId: null });
          }
          const parsed = visitSchema.safeParse(
            await request.json().catch(() => null),
          );
          const { cf } = request as Request & {
            cf?: { country?: string; city?: string };
          };
          const viewId = crypto.randomUUID();
          const viewer = await getParticipant(request, share);
          await db.batch([
            db
              .update(uploads)
              .set({ views: sql`${uploads.views} + 1` })
              .where(eq(uploads.id, params.id)),
            db.insert(viewEvents).values({
              id: viewId,
              uploadId: params.id,
              country: cf?.country ?? request.headers.get("cf-ipcountry"),
              city: cf?.city ?? null,
              referrer: parsed.data?.referrer?.trim() || null,
              device: deviceFrom(request.headers.get("user-agent")),
              ...identityOf(viewer),
            }),
          ]);
          return json({ viewId });
        }),

      PATCH: ({ params, request }) =>
        withShareAccess(request, params.id, async (share) => {
          await ensureSchema();
          const parsed = progressSchema.safeParse(
            await request.json().catch(() => null),
          );
          if (!parsed.success) return json({ error: "Invalid progress" }, 400);
          const { viewId, watched, furthest } = parsed.data;
          const viewer = share.isOwner
            ? null
            : await getParticipant(request, share);
          await db
            .update(viewEvents)
            .set({
              watched: sql`max(coalesce(${viewEvents.watched}, 0), ${watched})`,
              furthest: sql`max(coalesce(${viewEvents.furthest}, 0), ${furthest})`,
              ...identityOf(viewer),
            })
            .where(
              and(
                eq(viewEvents.id, viewId),
                eq(viewEvents.uploadId, params.id),
              ),
            );
          return json({ saved: true });
        }),

      OPTIONS: () => optionsResponse(),
    },
  },
});
