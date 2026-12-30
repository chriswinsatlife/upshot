import { useEffect, useRef } from "react";
import { usePlayer } from "@/lib/player";
import { send } from "@/lib/send";

const REPORT_EVERY_MS = 15_000;
const SAME_VISIT_MS = 30 * 60_000;
const LONGEST_STEP = 1.5;

interface Visit {
  viewId: string;
  watched: number;
  furthest: number;
  at: number;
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
  duration: number | null,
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
    let last = player.time();
    let reported = watched;

    const remember = (viewId: string) => {
      visit = { viewId, watched, furthest, at: Date.now() };
      saveVisit(id, visit);
    };
    if (visit) remember(visit.viewId);
    else {
      void send<{ viewId: string | null }>(`/api/view/${id}`, "POST", {
        referrer: document.referrer || null,
      }).then((result) => {
        if (result.ok && result.data.viewId) remember(result.data.viewId);
      });
    }

    const unsubscribe = player.subscribe(() => {
      const now = player.time();
      const step = now - last;
      if (step > 0 && step < LONGEST_STEP) {
        watched += step;
        if (duration) {
          furthest = Math.max(furthest, Math.min(1, now / duration));
        }
      }
      last = now;
    });

    const report = (force = false) => {
      if (!visit || (watched === reported && !force)) return;
      reported = watched;
      remember(visit.viewId);
      void fetch(`/api/view/${id}`, {
        method: "PATCH",
        keepalive: true,
        headers: { "content-type": "application/json" },
        body: JSON.stringify({ viewId: visit.viewId, watched, furthest }),
      }).catch(() => undefined);
    };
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
  }, [id, duration, enabled, player]);
}
