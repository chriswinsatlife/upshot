import type { Chapter } from "@/components/video-player";
import { formatDuration } from "@/lib/format";

interface SummaryPanelProps {
  summary: string | null;
  chapters: Array<Chapter>;
  currentChapter: Chapter | null;
  onSeek: (time: number) => void;
  className?: string;
}

/** The recording's summary, followed by chapters that seek the player. */
export function SummaryPanel({
  summary,
  chapters,
  currentChapter,
  onSeek,
  className,
}: SummaryPanelProps) {
  return (
    <div className={`overflow-y-auto ${className ?? ""}`}>
      {summary && (
        <p className="text-sm leading-relaxed text-pretty whitespace-pre-line text-neutral-800">
          {summary}
        </p>
      )}
      {chapters.length > 0 && (
        <section className={summary ? "mt-7" : undefined}>
          <h2 className="text-base font-semibold text-neutral-900">Chapters</h2>
          <ol className="mt-1">
            {chapters.map((chapter, index) => {
              const isCurrent = chapter === currentChapter;
              return (
                <li
                  key={`${chapter.startTime}-${index}`}
                  className="border-t border-neutral-200 first:border-t-0"
                >
                  <button
                    onClick={() => onSeek(chapter.startTime)}
                    aria-current={isCurrent ? "true" : undefined}
                    className={`flex w-full cursor-pointer items-baseline gap-4 py-2.5 text-left text-sm transition-colors hover:text-neutral-900 focus-visible:ring-2 focus-visible:ring-neutral-900/20 focus-visible:outline-none ${
                      isCurrent
                        ? "font-medium text-neutral-900"
                        : "text-neutral-700"
                    }`}
                  >
                    <span className="min-w-9 shrink-0 font-normal text-neutral-500 tabular-nums">
                      {formatDuration(chapter.startTime)}
                    </span>
                    <span className="min-w-0 text-pretty break-words">
                      {chapter.title}
                    </span>
                  </button>
                </li>
              );
            })}
          </ol>
        </section>
      )}
    </div>
  );
}
