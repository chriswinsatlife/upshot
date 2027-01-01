import { useEffect, useState, useSyncExternalStore } from "react";
import { videoActionSchema } from "./video-action";
import type { VideoAction } from "./video-action";
import { playedRanges, playedSeconds } from "@/lib/playback";
import { usePlayer } from "@/lib/player";

export function playedPercent(video: HTMLVideoElement) {
  if (!Number.isFinite(video.duration) || video.duration <= 0) return 0;
  const seconds = playedSeconds(playedRanges(video));
  if (seconds <= 0) return 0;
  return Math.max(
    1,
    Math.min(100, Math.floor((100 * seconds) / video.duration)),
  );
}

function startVisit(endpoint: string) {
  const session = crypto.randomUUID();
  let acknowledged = 0;
  let clicked = false;
  let clickAcknowledged = false;
  const pending = new Set<string>();
  return async (video: HTMLVideoElement | null, click = false) => {
    clicked ||= click;
    const watched = video ? playedPercent(video) : 0;
    const sendClick = clicked && !clickAcknowledged;
    if (watched <= acknowledged && !sendClick) return;
    const key = watched + ":" + sendClick;
    if (pending.has(key)) return;
    pending.add(key);
    try {
      const response = await fetch(endpoint, {
        method: "POST",
        headers: { "Content-Type": "application/json" },
        body: JSON.stringify({ session, watched, clicked: sendClick }),
        keepalive: true,
      });
      if (response.ok) {
        // Requests can finish out of order. Only successful reports advance the watermark.
        acknowledged = Math.max(acknowledged, watched);
        clickAcknowledged ||= sendClick;
      } else if (response.status === 400 && sendClick) {
        // A removed link should not block future playback reports.
        clicked = false;
      }
    } catch {
      // Keep progress pending for the next interval, reconnect, or page exit.
    } finally {
      pending.delete(key);
    }
  };
}

export function useEngagement(id: string, track: boolean, showAction = true) {
  const player = usePlayer();
  const video = useSyncExternalStore(
    player.subscribe,
    player.element,
    () => null,
  );
  const [action, setAction] = useState<VideoAction | null>(null);
  const [visit, setVisit] = useState<ReturnType<typeof startVisit> | null>(
    null,
  );
  const endpoint = "/api/engagement/" + encodeURIComponent(id);
  useEffect(() => {
    setVisit(() => (track ? startVisit(endpoint) : null));
  }, [endpoint, track]);

  useEffect(() => {
    setAction(null);
    if (!showAction) return;
    const controller = new AbortController();
    void fetch(endpoint, { signal: controller.signal })
      .then((response) => (response.ok ? response.json() : null))
      .then((value: unknown) => {
        const result = videoActionSchema.safeParse(value);
        if (!controller.signal.aborted && result.success)
          setAction(result.data);
      })
      .catch(() => {
        /* An older worker has no action endpoint. */
      });
    return () => controller.abort();
  }, [endpoint, showAction]);

  useEffect(() => {
    if (!visit) return;
    const flush = () => {
      void visit(video);
    };
    const timer = window.setInterval(flush, 10000);
    video?.addEventListener("pause", flush);
    video?.addEventListener("ended", flush);
    window.addEventListener("online", flush);
    window.addEventListener("pagehide", flush);
    document.addEventListener("visibilitychange", flush);
    return () => {
      flush();
      clearInterval(timer);
      video?.removeEventListener("pause", flush);
      video?.removeEventListener("ended", flush);
      window.removeEventListener("online", flush);
      window.removeEventListener("pagehide", flush);
      document.removeEventListener("visibilitychange", flush);
    };
  }, [visit, video]);
  return {
    action,
    click: () => {
      void visit?.(video, true);
    },
  };
}
