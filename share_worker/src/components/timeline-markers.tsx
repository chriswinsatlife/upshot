import { ChatCircleIcon } from "@phosphor-icons/react";
import { useEffect, useState } from "react";
import { createPortal } from "react-dom";
import type { RefObject } from "react";
import type { Comment, Reaction } from "@/db/schema";
import type { Chapter } from "@/components/video-player";
import { formatDuration } from "@/lib/format";

/** Markers closer than this share one marker with a count. */
const MARKER_SPACING = 30;

interface TimelineMarkersProps {
  playerRef: RefObject<HTMLElement | null>;
  duration: number;
  chapters: Array<Chapter>;
  comments: Array<Comment>;
  reactions: Array<Reaction>;
  onSeek: (time: number) => void;
}

interface Track {
  controls: HTMLElement;
  left: number;
  top: number;
  width: number;
}

interface Marker {
  time: number;
  label: string;
  /** Null marks a comment. */
  emoji: string | null;
}

/**
 * Chapter ticks, comments, and reactions on the player's own time slider.
 * Everything renders inside the skin's control bar, so markers appear and
 * hide together with the controls.
 */
export function TimelineMarkers({
  playerRef,
  duration,
  chapters,
  comments,
  reactions,
  onSeek,
}: TimelineMarkersProps) {
  const [track, setTrack] = useState<Track | null>(null);

  useEffect(() => {
    const controls =
      playerRef.current?.querySelector<HTMLElement>(".media-controls");
    const slider = controls?.querySelector<HTMLElement>(
      '.media-slider[data-orientation="horizontal"]',
    );
    if (!controls || !slider) return;

    const measure = () => {
      // Offsets, unlike client rects, ignore the controls' hide transform.
      let left = 0;
      let top = slider.offsetHeight / 2;
      for (
        let element: HTMLElement | null = slider;
        element && element !== controls;
        element = element.offsetParent as HTMLElement | null
      ) {
        left += element.offsetLeft;
        top += element.offsetTop;
      }
      setTrack({ controls, left, top, width: slider.offsetWidth });
    };
    measure();
    const observer = new ResizeObserver(measure);
    observer.observe(controls);
    observer.observe(slider);
    return () => observer.disconnect();
  }, [playerRef]);

  if (!track || track.width === 0 || !(duration > 0)) return null;

  const position = (time: number) =>
    Math.min(Math.max(time / duration, 0), 1) * track.width;

  const markers: Array<Marker> = [
    ...comments.flatMap((comment) =>
      comment.timestamp === null
        ? []
        : [
            {
              time: comment.timestamp,
              label: `${comment.authorName}: ${comment.text}`,
              emoji: null,
            },
          ],
    ),
    ...reactions.map((reaction) => ({
      time: reaction.timestamp,
      label: `${reaction.authorName} ${reaction.emoji}`,
      emoji: reaction.emoji,
    })),
  ].sort((a, b) => a.time - b.time);

  const groups: Array<Array<Marker>> = [];
  for (const marker of markers) {
    const group = groups.at(-1);
    if (
      group &&
      position(marker.time) - position(group[0].time) < MARKER_SPACING
    ) {
      group.push(marker);
    } else {
      groups.push([marker]);
    }
  }

  return createPortal(
    <div
      className="pointer-events-none absolute h-0"
      style={{ left: track.left, top: track.top, width: track.width }}
    >
      {chapters
        .filter((chapter) => chapter.startTime > 0)
        .map((chapter) => (
          <span
            key={chapter.startTime}
            aria-hidden="true"
            className="absolute h-2 w-0.5 -translate-x-1/2 -translate-y-1/2 bg-black"
            style={{ left: position(chapter.startTime) }}
          />
        ))}
      {groups.map((group) => {
        const [first] = group;
        const label = group
          .map((marker) => `${formatDuration(marker.time)} ${marker.label}`)
          .join("\n");
        return (
          <button
            key={`${first.time}-${first.label}`}
            title={label}
            aria-label={label}
            onClick={() => onSeek(first.time)}
            className={`pointer-events-auto absolute bottom-6 flex size-7 -translate-x-1/2 cursor-pointer items-center justify-center rounded-full text-sm leading-none ring-1 focus-visible:ring-2 focus-visible:ring-white focus-visible:outline-none ${
              first.emoji
                ? "bg-white text-neutral-900 ring-neutral-300"
                : "bg-neutral-900 text-white ring-white/70"
            }`}
            style={{ left: position(first.time) }}
          >
            {first.emoji ?? <ChatCircleIcon size={15} weight="fill" />}
            {group.length > 1 && (
              <span className="absolute -top-1.5 -right-1.5 flex h-4 min-w-4 items-center justify-center rounded-full bg-white px-1 text-[11px] leading-none font-medium text-neutral-900 tabular-nums ring-1 ring-neutral-300">
                {group.length}
              </span>
            )}
          </button>
        );
      })}
    </div>,
    track.controls,
  );
}
