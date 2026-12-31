import { useEffect, useRef } from "react";
import type { PlayedRange } from "@/lib/playback";
import { playedRanges, playedSeconds } from "@/lib/playback";
import { usePlayer } from "@/lib/player";
import { send } from "@/lib/send";

const REPORT_EVERY_MS = 15_000;
const SAME_VISIT_MS = 30 * 60_000;

interface Visit {
  viewId: string;
  watched: number;
  furthest: number;
  at: number;
  ranges?: Array<PlayedRange>;
}

const storageKey = (id: string) => `upshot_visit_${id}`;

function readVisit(id: string): Visit | null {
  try {
    const visit = JSON.parse(
      localStorage.getItem(storageKey(id)) ?? "null",
    ) as Visit | null;
    return visit && Date.now() - visit.at < SAME_VISIT_MS ? visit : null;
  } catch {
    return null;
  }
}

function saveVisit(id: string, visit: Visit) {
  try {
    localStorage.setItem(storageKey(id), JSON.stringify(visit));
  } catch {
    return;
  }
}

export function useViewTracking(
  id: string,
  enabled: boolean,
  viewer: string | null,
) {
  const player = usePlayer();
  const identify = useRef<() => void>(() => undefined);

  useEffect(() => {
    if (viewer) identify.current();
  }, [viewer]);

  useEffect(() => {
    if (!enabled) return;
    let visit = readVisit(id);
    let watched = visit?.watched ?? 0;
    let furthest = visit?.furthest ?? 0;
    let ranges = visit?.ranges ?? [];
    // React can detach the element before the final effect cleanup.
    let video = player.element();
    // Stored ranges may include a final keepalive request that never arrived.
    // Replaying the high-water mark is safe because the server takes the max.
    let reported = 0;

    const remember = (viewId: string) => {
      visit = { viewId, watched, furthest, ranges, at: Date.now() };
      saveVisit(id, visit);
    };
    if (visit) remember(visit.viewId);
    else {
      void send<{ viewId: string | null }>(`/api/view/${id}`, "POST", {
        referrer: document.referrer || null,
      }).then((result) => {
        if (result.ok && result.data.viewId) {
          remember(result.data.viewId);
          report();
        }
      });
    }

    // Count actual playback, even if a short seek looks like a timeupdate.
    // Keep the furthest played point separately for the retention chart.
    const measure = () => {
      video = player.element() ?? video;
      if (!video || !Number.isFinite(video.duration) || video.duration <= 0)
        return;
      ranges = playedRanges(video, ranges);
      if (!ranges.length) return;
      watched = Math.max(watched, playedSeconds(ranges));
      furthest = Math.max(
        furthest,
        Math.min(1, ranges[ranges.length - 1][1] / video.duration),
      );
    };
    const unsubscribe = player.subscribe(() => {
      video = player.element() ?? video;
      if (video?.paused) measure();
    });
    const report = (force = false) => {
      measure();
      if (!visit || (watched === reported && !force)) return;
      const sent = watched;
      remember(visit.viewId);
      void fetch(`/api/view/${id}`, {
        method: "PATCH",
        keepalive: true,
        headers: { "content-type": "application/json" },
        body: JSON.stringify({ viewId: visit.viewId, watched, furthest }),
      })
        .then((response) => {
          if (response.ok) reported = Math.max(reported, sent);
        })
        .catch(() => undefined);
    };
    if (visit && watched > 0) report();
    identify.current = () => report(true);
    const onPageHide = () => report();
    const timer = window.setInterval(onPageHide, REPORT_EVERY_MS);
    const onHide = () => {
      if (document.visibilityState === "hidden") report();
    };
    document.addEventListener("visibilitychange", onHide);
    window.addEventListener("pagehide", onPageHide);
    return () => {
      report();
      unsubscribe();
      window.clearInterval(timer);
      document.removeEventListener("visibilitychange", onHide);
      window.removeEventListener("pagehide", onPageHide);
    };
  }, [id, enabled, player]);
}
