import { useCallback, useEffect, useMemo, useRef, useState } from "react";
import { PersonAvatar } from "./person-avatar";
import type { Comment, Reaction } from "@/db/schema";
import { Tooltip, TooltipContent, TooltipTrigger } from "@/kobra/ui/tooltip";
import { formatDuration } from "@/lib/format";
import { usePlayer } from "@/lib/player";
import { useShare } from "@/lib/use-share";
import { cn } from "@/lib/utils";

const MARKER_GAP = 34;
const FACES = 2;

type Marker =
  | { kind: "comment"; time: number; comment: Comment }
  | { kind: "reaction"; time: number; reaction: Reaction };

interface Cluster {
  left: number;
  markers: Array<Marker>;
}

export function useWidth() {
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
      <span className="grid size-6 place-items-center rounded-full bg-muted text-sm leading-none">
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

function markerId(marker: Marker): string {
  return marker.kind === "comment" ? marker.comment.id : marker.reaction.id;
}

function faceOf(marker: Marker): string {
  return marker.kind === "comment"
    ? marker.comment.viewerId
    : marker.reaction.emoji;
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
  const distinct = new Map(
    [first, ...cluster.markers].map((marker) => [faceOf(marker), marker]),
  );
  const faces = [...distinct.values()].slice(0, FACES);
  const extra = cluster.markers.length - faces.length;
  return (
    <Tooltip>
      <TooltipTrigger
        className="absolute top-0 -translate-x-1/2 rounded-full outline-none focus-visible:ring-3 focus-visible:ring-ring/50"
        style={{ left: cluster.left }}
        aria-label={`${describe(first)}, ${formatDuration(first.time)}`}
        onClick={() => onOpen(first)}
      >
        <span className="flex items-center transition-transform duration-150 ease-out hover:scale-110 motion-reduce:transition-none">
          {faces.map((marker, index) => (
            <span
              key={markerId(marker)}
              className={cn(
                "rounded-full ring-2 ring-background",
                index > 0 && "-ms-1.5",
              )}
              style={{ zIndex: faces.length - index }}
            >
              <MarkerFace marker={marker} />
            </span>
          ))}
          {extra > 0 ? (
            <span className="ms-0.5 text-xs text-muted-foreground tabular-nums">
              +{extra}
            </span>
          ) : null}
        </span>
      </TooltipTrigger>
      <TooltipContent>
        <span className="grid max-w-60 gap-1">
          {cluster.markers.slice(0, 4).map((marker) => (
            <span key={markerId(marker)} className="line-clamp-2">
              {describe(marker)}
            </span>
          ))}
        </span>
      </TooltipContent>
    </Tooltip>
  );
}

export function useHasMarkers(): boolean {
  const { comments, reactions } = useShare();
  return (
    reactions.length > 0 ||
    comments.some((comment) => comment.timestamp !== null)
  );
}

export function TimelineMarkers({
  onOpenComment,
}: {
  onOpenComment: (commentId: string) => void;
}) {
  const { item, comments, reactions } = useShare();
  const player = usePlayer();
  const { width, measure } = useWidth();
  const duration = item.duration ?? 0;

  const clusters = useMemo(() => {
    const markers: Array<Marker> = [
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
    return duration > 0
      ? clusterMarkers(
          markers.sort((a, b) => a.time - b.time),
          duration,
          width,
        )
      : [];
  }, [comments, reactions, duration, width]);

  return (
    <div ref={measure} className="relative h-6">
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
  );
}
