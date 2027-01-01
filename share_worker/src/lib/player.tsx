import {
  createContext,
  use,
  useCallback,
  useMemo,
  useRef,
  useSyncExternalStore,
} from "react";
import type { ReactNode } from "react";

interface Player {
  attach: (element: HTMLVideoElement | null) => void;
  element: () => HTMLVideoElement | null;
  time: () => number;
  seek: (seconds: number, play?: boolean) => void;
  pause: () => void;
  subscribe: (listener: () => void) => () => void;
}

const PlayerContext = createContext<Player | null>(null);

const TIME_EVENTS = ["timeupdate", "seeking", "seeked", "loadedmetadata"];

function createPlayer(): Player {
  let video: HTMLVideoElement | null = null;
  let detach: (() => void) | null = null;
  let pending: { seconds: number; play: boolean } | null = null;
  const listeners = new Set<() => void>();
  const notify = () => {
    for (const listener of listeners) listener();
  };

  return {
    attach(element) {
      detach?.();
      detach = null;
      video = element;
      notify();
      if (!element) return;
      for (const event of TIME_EVENTS) element.addEventListener(event, notify);
      const applyPending = () => {
        if (!pending) return;
        const { seconds, play } = pending;
        pending = null;
        element.currentTime = seconds;
        if (play) void element.play().catch(() => undefined);
      };
      element.addEventListener("loadedmetadata", applyPending);
      if (element.readyState >= 1) applyPending();
      detach = () => {
        for (const event of TIME_EVENTS) {
          element.removeEventListener(event, notify);
        }
        element.removeEventListener("loadedmetadata", applyPending);
      };
    },
    element: () => video,
    time: () => pending?.seconds ?? video?.currentTime ?? 0,
    seek(seconds, play = false) {
      if (!video || video.readyState < 1) {
        pending = { seconds, play };
        notify();
        return;
      }
      video.currentTime = seconds;
      if (play) void video.play().catch(() => undefined);
    },
    pause() {
      if (pending) pending.play = false;
      video?.pause();
    },
    subscribe(listener) {
      listeners.add(listener);
      return () => listeners.delete(listener);
    },
  };
}

export function PlayerProvider({ children }: { children: ReactNode }) {
  const player = useRef<Player | null>(null);
  player.current ??= createPlayer();
  return <PlayerContext value={player.current}>{children}</PlayerContext>;
}

export function usePlayer(): Player {
  const player = use(PlayerContext);
  if (!player) throw new Error("usePlayer needs a PlayerProvider");
  return player;
}

export function usePlayerValue<T extends string | number | null>(
  select: (seconds: number) => T,
): T {
  const player = usePlayer();
  const read = () => select(player.time());
  return useSyncExternalStore(player.subscribe, read, () => select(0));
}

export function useWholeSecond(): number {
  return usePlayerValue(useMemo(() => Math.floor, []));
}

export function useSeek() {
  const player = usePlayer();
  return useCallback((seconds: number) => player.seek(seconds, true), [player]);
}
