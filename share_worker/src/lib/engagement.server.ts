import { env } from "cloudflare:workers";

export function videoAction(id: string) {
  return env.DB.prepare(
    "SELECT label, url FROM video_actions WHERE upload_id = ?",
  )
    .bind(id)
    .first<{ label: string; url: string }>();
}

// Desktop counts distinct ranges played during a page load. The web owner's
// retention view separately tracks the furthest position in a longer visit.
export async function playbackInsights(id: string) {
  const [totals, clicks, recent, action] = await Promise.all([
    env.DB.prepare(
      `SELECT count(*) AS plays,
      coalesce(round(avg(watched), 1),0) AS average,
      count(CASE WHEN watched >= 95 THEN 1 END) AS completed
      FROM watch_sessions WHERE upload_id = ? AND watched > 0`,
    )
      .bind(id)
      .first(),
    env.DB.prepare(
      "SELECT count(*) AS clicks FROM watch_sessions WHERE upload_id = ? AND clicked = 1",
    )
      .bind(id)
      .first(),
    env.DB.prepare(
      "SELECT started, watched, clicked FROM watch_sessions WHERE upload_id = ? ORDER BY started DESC, rowid DESC LIMIT 10",
    )
      .bind(id)
      .all(),
    videoAction(id),
  ]);
  return { ...totals, ...clicks, recent: recent.results, action };
}
