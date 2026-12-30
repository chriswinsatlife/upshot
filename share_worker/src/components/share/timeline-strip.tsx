import { useCallback, useState } from "react";
import { StoryboardFrame } from "./storyboard-frame";
import { TimelineMarkers, useHasMarkers, useWidth } from "./timeline-markers";
import type { KeyboardEvent, PointerEvent } from "react";
import { formatDuration } from "@/lib/format";
import { usePlayer, usePlayerValue, useWholeSecond } from "@/lib/player";
import { useShare } from "@/lib/use-share";

const FRAME_HEIGHT = 52;
const STEP_SECONDS = 5;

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
  const { item } = useShare();
  const hasMarkers = useHasMarkers();
  const player = usePlayer();
  const second = useWholeSecond();
  const { width, measure } = useWidth();
  const [hover, setHover] = useState<number | null>(null);
  const [dragging, setDragging] = useState(false);
  const { storyboard, chapters } = item;
  const duration = item.duration ?? 0;

  if (duration <= 0 || !storyboard) return null;

  const frameWidth =
    (FRAME_HEIGHT * storyboard.tileWidth) / storyboard.tileHeight;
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
        className="relative h-13 touch-none rounded-lg outline-none focus-visible:ring-3 focus-visible:ring-ring/50"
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
        <div className="flex size-full overflow-hidden rounded-lg bg-muted dark:ring-1 dark:ring-white/10">
          {Array.from({ length: frameCount }, (_, index) => (
            <StoryboardFrame
              key={index}
              shareId={item.id}
              meta={storyboard}
              time={((index + 0.5) / frameCount) * duration}
              width={frameWidth}
            />
          ))}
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
      {hasMarkers ? (
        <div className="pt-2">
          <TimelineMarkers onOpenComment={onOpenComment} />
        </div>
      ) : null}
    </section>
  );
}
