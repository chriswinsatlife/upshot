import { StoryboardFrame } from "./storyboard-frame";
import { formatDuration } from "@/lib/format";
import { usePlayerValue, useSeek } from "@/lib/player";
import { useShare } from "@/lib/use-share";
import { cn } from "@/lib/utils";

const FRAME_WIDTH = 88;
const FRAME_SECONDS = 0.05;

export function ChaptersPanel() {
  const { item } = useShare();
  const { chapters, storyboard } = item;
  const seek = useSeek();
  const active = usePlayerValue((seconds) =>
    chapters.findLastIndex(
      (chapter) => seconds + FRAME_SECONDS >= chapter.start,
    ),
  );
  return (
    <ol className="grid min-h-0 flex-1 content-start gap-0.5 overflow-y-auto px-2 py-3">
      {chapters.map((chapter, index) => (
        <li key={chapter.start}>
          <button
            type="button"
            aria-current={index === active || undefined}
            className={cn(
              "flex w-full items-center gap-3 rounded-lg p-2 text-start transition-colors duration-150 outline-none hover:bg-muted focus-visible:ring-3 focus-visible:ring-ring/50",
              index === active && "bg-muted",
            )}
            onClick={() => seek(chapter.start)}
          >
            {storyboard ? (
              <StoryboardFrame
                shareId={item.id}
                meta={storyboard}
                time={chapter.start + 0.5}
                width={FRAME_WIDTH}
                className="rounded-md ring-1 ring-foreground/10"
              />
            ) : null}
            <span className="grid min-w-0 gap-0.5">
              <span className="line-clamp-2 text-sm leading-snug font-medium">
                {chapter.title}
              </span>
              <span className="font-mono text-xs text-muted-foreground tabular-nums">
                {formatDuration(chapter.start)}
              </span>
            </span>
          </button>
        </li>
      ))}
    </ol>
  );
}
