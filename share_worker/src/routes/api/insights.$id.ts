import { createFileRoute } from "@tanstack/react-router";
import { env } from "cloudflare:workers";
import { asc, count, eq } from "drizzle-orm";
import type { Insights, Viewer } from "@/lib/insights";
import type { ViewEvent } from "@/db/schema";
import { db } from "@/db";
import { comments, reactions, viewEvents } from "@/db/schema";
import { withOwner } from "@/lib/access.server";
import { json, optionsResponse } from "@/lib/api.server";
import { playbackInsights } from "@/lib/engagement.server";
import { ensureSchema, getUploadById } from "@/lib/uploads.server";
import { videoActionSchema } from "@/lib/video-action";

const action = videoActionSchema.nullable();
const DAYS = 14;
const DAY_MS = 86_400_000;
const FINISHED = 0.9;
const RETENTION_STEPS = 20;
const TOP = 5;
const SHOWN_VIEWERS = 100;

function sourceName(referrer: string | null, origin: string): string {
  if (!referrer) return "Direct";
  try {
    const { hostname } = new URL(referrer);
    return hostname === new URL(origin).hostname
      ? "Direct"
      : hostname.replace(/^www\./, "");
  } catch {
    return "Direct";
  }
}

function countryName(code: string | null): string {
  if (!code || !/^[A-Z]{2}$/.test(code)) return "Unknown";
  return new Intl.DisplayNames(["en"], { type: "region" }).of(code) ?? code;
}

function ranked(names: Array<string>) {
  const totals = new Map<string, number>();
  for (const name of names) totals.set(name, (totals.get(name) ?? 0) + 1);
  return [...totals]
    .map(([name, views]) => ({ name, views }))
    .sort((a, b) => b.views - a.views)
    .slice(0, TOP);
}

function dailyViews(events: Array<ViewEvent>) {
  const today = Math.floor(Date.now() / DAY_MS);
  const totals = new Map<string, number>();
  for (const event of events) {
    const day = event.createdAt.slice(0, 10);
    totals.set(day, (totals.get(day) ?? 0) + 1);
  }
  return Array.from({ length: DAYS }, (_, index) => {
    const day = new Date((today - DAYS + 1 + index) * DAY_MS)
      .toISOString()
      .slice(0, 10);
    return { day, views: totals.get(day) ?? 0 };
  });
}

const largest = (a: number | null, b: number | null) =>
  a === null ? b : b === null ? a : Math.max(a, b);

function viewersOf(events: Array<ViewEvent>): Array<Viewer> {
  const viewers = new Map<string, Viewer>();
  for (const event of events) {
    const id = event.viewerId ?? event.id;
    const earlier = viewers.get(id);
    viewers.set(id, {
      id,
      name: event.viewerName ?? earlier?.name ?? null,
      avatar: event.viewerAvatar ?? earlier?.avatar ?? null,
      country: event.country
        ? countryName(event.country)
        : (earlier?.country ?? null),
      device: event.device ?? earlier?.device ?? null,
      visits: (earlier?.visits ?? 0) + 1,
      watched: largest(event.watched, earlier?.watched ?? null),
      furthest: largest(event.furthest, earlier?.furthest ?? null),
      lastSeen: event.createdAt,
    });
  }
  return [...viewers.values()]
    .sort((a, b) => b.lastSeen.localeCompare(a.lastSeen))
    .slice(0, SHOWN_VIEWERS);
}

export const Route = createFileRoute("/api/insights/$id")({
  server: {
    handlers: {
      GET: ({ params, request }) =>
        withOwner(request, async () => {
          await ensureSchema();
          const upload = await getUploadById(params.id);
          if (!upload) return json({ error: "Upload not found" }, 404);
          const [events, [commentTotal], [reactionTotal]] = await Promise.all([
            db.query.viewEvents.findMany({
              where: eq(viewEvents.uploadId, params.id),
              orderBy: asc(viewEvents.createdAt),
            }),
            db
              .select({ total: count() })
              .from(comments)
              .where(eq(comments.uploadId, params.id)),
            db
              .select({ total: count() })
              .from(reactions)
              .where(eq(reactions.uploadId, params.id)),
          ]);
          const watchers = events.filter((event) => event.furthest !== null);
          const share = (position: number) =>
            watchers.filter((event) => (event.furthest ?? 0) >= position)
              .length / watchers.length;
          // Seeking near the end increases reach, not completion.
          const finishAt = (upload.duration ?? 0) * FINISHED;
          const insights: Insights = {
            views: upload.views,
            comments: commentTotal.total,
            reactions: reactionTotal.total,
            watchedSeconds:
              watchers.length > 0
                ? watchers.reduce(
                    (sum, event) => sum + (event.watched ?? 0),
                    0,
                  ) / watchers.length
                : null,
            finishedShare:
              watchers.length > 0 && finishAt > 0
                ? watchers.filter((event) => (event.watched ?? 0) >= finishAt)
                    .length / watchers.length
                : null,
            viewers: viewersOf(events),
            daily: dailyViews(events),
            retention:
              watchers.length > 0
                ? Array.from({ length: RETENTION_STEPS + 1 }, (_, index) => {
                    const position = index / RETENTION_STEPS;
                    return { position, share: share(position) };
                  })
                : [],
            countries: ranked(
              events.map((event) => countryName(event.country)),
            ),
            sources: ranked(
              events.map((event) => sourceName(event.referrer, request.url)),
            ),
            devices: ranked(events.map((event) => event.device ?? "Other")),
          };
          return json(
            upload.mediaType === "video"
              ? { ...insights, ...(await playbackInsights(params.id)) }
              : insights,
          );
        }),
      PUT: ({ request, params: { id } }) =>
        withOwner(request, async () => {
          const upload = await getUploadById(id);
          if (upload?.mediaType !== "video") return json(null, 404);
          const result = action.safeParse(
            await request.json().catch(() => undefined),
          );
          if (!result.success)
            return json({ error: "Enter a label and HTTPS URL" }, 400);
          if (result.data) {
            await env.DB.prepare(
              "INSERT OR REPLACE INTO video_actions (upload_id,label,url) VALUES (?,?,?)",
            )
              .bind(id, result.data.label, result.data.url)
              .run();
          } else {
            await env.DB.prepare(
              "DELETE FROM video_actions WHERE upload_id = ?",
            )
              .bind(id)
              .run();
          }
          return json({ ok: true });
        }),
      OPTIONS: () => optionsResponse(),
    },
  },
});
