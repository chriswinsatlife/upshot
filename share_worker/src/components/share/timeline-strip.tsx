import { useCallback, useEffect, useMemo, useRef, useState } from "react";
import { PersonAvatar } from "./person-avatar";
import { StoryboardFrame } from "./storyboard-frame";
import type { KeyboardEvent, PointerEvent } from "react";
import type { Comment, Reaction } from "@/db/schema";
import { Tooltip, TooltipContent, TooltipTrigger } from "@/kobra/ui/tooltip";
import { formatDuration } from "@/lib/format";
import { usePlayer, usePlayerValue, useWholeSecond } from "@/lib/player";
import { useShare } from "@/lib/use-share";
import { cn } from "@/lib/utils";

const FRAME_HEIGHT = 52;
const MARKER_GAP = 30;
const STEP_SECONDS = 5;

type Marker =
  | { kind: "comment"; time: number; comment: Comment }
  | { kind: "reaction"; time: number; reaction: Reaction };

interface Cluster {
  left: number;
  markers: Array<Marker>;
}

function useWidth() {
  const [width, setWidth] = useState(0);
  const observer = useRef<ResizeObserver | null>(null);
  const measure = useCallback((element: HTMLElement | null) => {
    observer.current?.disconnect();
    if (!element) return;
    observer.current = new ResizeObserver(([entry]) =>
      setWidth(entry.contentRect.width),
    );
    observer.current.observe(element);
  }, []);
  useEffect(() => () => observer.current?.disconnect(), []);
  return { width, measure };
}

function clusterMarkers(
  markers: Array<Marker>,
  duration: number,
  width: number,
): Array<Cluster> {
  const clusters: Array<Cluster> = [];
  for (const marker of markers) {
    const left = Math.min(
      width - MARKER_GAP / 2,
      Math.max(MARKER_GAP / 2, (marker.time / duration) * width),
    );
    const previous = clusters.at(-1);
    if (previous && left - previous.left < MARKER_GAP) {
      previous.markers.push(marker);
    } else {
      clusters.push({ left, markers: [marker] });
    }
  }
  return clusters;
}

function MarkerFace({ marker }: { marker: Marker }) {
  if (marker.kind === "reaction") {
    return (
      <span className="grid size-6 place-items-center rounded-full bg-background text-sm leading-none ring-1 ring-border">
        {marker.reaction.emoji}
      </span>
    );
  }
  const { authorName, authorAvatar } = marker.comment;
  return (
    <PersonAvatar
      size="sm"
      person={{ name: authorName, avatar: authorAvatar }}
    />
  );
}

function describe(marker: Marker): string {
  if (marker.kind === "reaction") {
    return `${marker.reaction.authorName} ${marker.reaction.emoji}`;
  }
  const { authorName, text, mediaType } = marker.comment;
  const media = mediaType === "audio" ? "Voice comment" : "Video comment";
  return `${authorName}: ${text || media}`;
}

function MarkerCluster({
  cluster,
  onOpen,
}: {
  cluster: Cluster;
  onOpen: (marker: Marker) => void;
}) {
  const first =
    cluster.markers.find((marker) => marker.kind === "comment") ??
    cluster.markers[0];
  const extra = cluster.markers.length - 1;
  return (
    <Tooltip>
      <TooltipTrigger
        className="absolute top-0 flex -translate-x-1/2 flex-col items-center rounded-full outline-none focus-visible:ring-3 focus-visible:ring-ring/50"
        style={{ left: cluster.left }}
        aria-label={`${describe(first)}, ${formatDuration(first.time)}`}
        onClick={() => onOpen(first)}
      >
        <span aria-hidden className="h-2 w-px bg-border" />
        <span className="relative transition-transform duration-150 ease-out hover:scale-110 motion-reduce:transition-none">
          <MarkerFace marker={first} />
          {extra > 0 ? (
            <span className="absolute -end-1.5 -top-1 rounded-full bg-foreground px-1 text-[0.625rem] leading-4 font-bold text-background tabular-nums ring-2 ring-background">
              +{extra}
            </span>
          ) : null}
        </span>
      </TooltipTrigger>
      <TooltipContent>
        <span className="grid max-w-60 gap-1">
          {cluster.markers.slice(0, 4).map((marker) => (
            <span
              key={
                marker.kind === "comment"
                  ? marker.comment.id
                  : marker.reaction.id
              }
              className="line-clamp-2"
            >
              {describe(marker)}
            </span>
          ))}
        </span>
      </TooltipContent>
    </Tooltip>
  );
}

function Playhead({ duration }: { duration: number }) {
  const percent = usePlayerValue(
    useCallback(
      (seconds: number) =>
        Math.round(Math.min(1, seconds / duration) * 1000) / 10,
      [duration],
    ),
  );
  return (
    <span
      aria-hidden
      className="pointer-events-none absolute -inset-y-1 w-0.5 -translate-x-1/2 rounded-full bg-foreground shadow-[0_0_0_1.5px_var(--background)]"
      style={{ left: `${percent}%` }}
    />
  );
}

export function TimelineStrip({
  onOpenComment,
}: {
  onOpenComment: (commentId: string) => void;
}) {
  const { item, comments, reactions, canComment, canReact } = useShare();
  const player = usePlayer();
  const second = useWholeSecond();
  const { width, measure } = useWidth();
  const [hover, setHover] = useState<number | null>(null);
  const [dragging, setDragging] = useState(false);
  const { storyboard, chapters } = item;
  const duration = item.duration ?? 0;

  const markers = useMemo(() => {
    const list: Array<Marker> = [
      ...comments.flatMap((comment) =>
        comment.timestamp === null
          ? []
          : [{ kind: "comment" as const, time: comment.timestamp, comment }],
      ),
      ...reactions.map((reaction) => ({
        kind: "reaction" as const,
        time: reaction.timestamp,
        reaction,
      })),
    ];
    return list.sort((a, b) => a.time - b.time);
  }, [comments, reactions]);
  const clusters = useMemo(
    () => clusterMarkers(markers, duration, width),
    [markers, duration, width],
  );

  if (duration <= 0 || (!storyboard && markers.length === 0)) return null;

  const frameWidth = storyboard
    ? (FRAME_HEIGHT * storyboard.tileWidth) / storyboard.tileHeight
    : 0;
  const frameCount =
    frameWidth > 0 && width > 0 ? Math.ceil(width / frameWidth) : 0;

  const fractionAt = (event: PointerEvent<HTMLElement>) => {
    const box = event.currentTarget.getBoundingClientRect();
    return Math.min(1, Math.max(0, (event.clientX - box.left) / box.width));
  };
  const onKeyDown = (event: KeyboardEvent) => {
    const step = { ArrowLeft: -STEP_SECONDS, ArrowRight: STEP_SECONDS }[
      event.key
    ];
    if (!step) return;
    event.preventDefault();
    player.seek(Math.min(duration, Math.max(0, player.time() + step)));
  };

  return (
    <section aria-label="Timeline" className="w-full min-w-0">
      <div
        ref={measure}
        role="slider"
        tabIndex={0}
        aria-label="Seek through frames"
        aria-valuemin={0}
        aria-valuemax={Math.round(duration)}
        aria-valuenow={second}
        aria-valuetext={formatDuration(second)}
        className={cn(
          "relative touch-none rounded-lg outline-none focus-visible:ring-3 focus-visible:ring-ring/50",
          storyboard ? "h-13" : "h-2",
        )}
        onKeyDown={onKeyDown}
        onPointerDown={(event) => {
          event.currentTarget.setPointerCapture(event.pointerId);
          setDragging(true);
          player.seek(fractionAt(event) * duration);
        }}
        onPointerMove={(event) => {
          const fraction = fractionAt(event);
          setHover(fraction);
          if (dragging) player.seek(fraction * duration);
        }}
        onPointerUp={() => setDragging(false)}
        onPointerCancel={() => setDragging(false)}
        onPointerLeave={() => setHover(null)}
      >
        <div className="flex size-full overflow-hidden rounded-lg bg-muted ring-1 ring-foreground/10">
          {storyboard
            ? Array.from({ length: frameCount }, (_, index) => (
                <StoryboardFrame
                  key={index}
                  shareId={item.id}
                  meta={storyboard}
                  time={((index + 0.5) / frameCount) * duration}
                  width={frameWidth}
                />
              ))
            : null}
        </div>
        {chapters.slice(1).map((chapter) => (
          <span
            key={chapter.start}
            aria-hidden
            className="pointer-events-none absolute inset-y-0 w-0.5 -translate-x-1/2 bg-background"
            style={{ left: `${(chapter.start / duration) * 100}%` }}
          />
        ))}
        <Playhead duration={duration} />
        {hover === null ? null : (
          <span
            aria-hidden
            className="pointer-events-none absolute inset-y-0 w-px bg-foreground/60"
            style={{ left: `${hover * 100}%` }}
          >
            <span className="absolute -top-7 left-1/2 -translate-x-1/2 rounded-md bg-foreground px-1.5 py-0.5 font-mono text-xs whitespace-nowrap text-background tabular-nums">
              {formatDuration(hover * duration)}
            </span>
          </span>
        )}
      </div>
      <div
        className={cn(
          "relative transition-[height] duration-200 ease-out motion-reduce:transition-none",
          (canComment || canReact) && clusters.length > 0 ? "h-9" : "h-0",
        )}
      >
        {clusters.map((cluster) => (
          <MarkerCluster
            key={cluster.left}
            cluster={cluster}
            onOpen={(marker) => {
              player.seek(marker.time);
              if (marker.kind === "comment") onOpenComment(marker.comment.id);
            }}
          />
        ))}
      </div>
    </section>
  );
}
