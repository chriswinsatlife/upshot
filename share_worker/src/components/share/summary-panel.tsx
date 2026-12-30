import { CheckIcon, CopyIcon, PencilIcon, SparklesIcon } from "lucide-react";
import { useState } from "react";
import { StoryboardFrame } from "./storyboard-frame";
import type { Chapter } from "@/lib/chapters";
import { Button } from "@/kobra/ui/button";
import {
  Empty,
  EmptyContent,
  EmptyDescription,
  EmptyHeader,
  EmptyMedia,
  EmptyTitle,
} from "@/kobra/ui/empty";
import { Textarea } from "@/kobra/ui/textarea";
import { formatDuration } from "@/lib/format";
import { usePlayerValue, useSeek } from "@/lib/player";
import { useCopy } from "@/lib/use-copy";
import { useShare } from "@/lib/use-share";
import { cn } from "@/lib/utils";

const FRAME_WIDTH = 88;

function SummaryEditor({ onDone }: { onDone: () => void }) {
  const { item, save } = useShare();
  const [text, setText] = useState(item.summary ?? "");
  const [saving, setSaving] = useState(false);
  return (
    <form
      className="grid gap-2"
      onSubmit={(event) => {
        event.preventDefault();
        setSaving(true);
        void save({ summary: text.trim() }).then((saved) => {
          setSaving(false);
          if (saved) onDone();
        });
      }}
    >
      <Textarea
        autoFocus
        aria-label="Summary"
        maxLength={2000}
        className="min-h-48"
        value={text}
        onChange={(event) => setText(event.target.value)}
      />
      <div className="flex justify-end gap-2">
        <Button type="button" variant="ghost" onClick={onDone}>
          Cancel
        </Button>
        <Button type="submit" loading={saving}>
          Save
        </Button>
      </div>
    </form>
  );
}

function ChapterList({ chapters }: { chapters: Array<Chapter> }) {
  const { item } = useShare();
  const seek = useSeek();
  const active = usePlayerValue((seconds) =>
    chapters.findLastIndex((chapter) => seconds >= chapter.start),
  );
  return (
    <ol className="-mx-2 grid gap-0.5">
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
            {item.storyboard ? (
              <StoryboardFrame
                shareId={item.id}
                meta={item.storyboard}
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

export function SummaryPanel() {
  const { item, isOwner } = useShare();
  const { copied, copy } = useCopy();
  const [editing, setEditing] = useState(false);

  if (!item.summary && !editing && item.chapters.length === 0) {
    return (
      <div className="flex flex-1 flex-col p-4">
        <Empty>
          <EmptyHeader>
            <EmptyMedia variant="icon">
              <SparklesIcon />
            </EmptyMedia>
            <EmptyTitle>No summary</EmptyTitle>
            <EmptyDescription>
              Upshot writes one after sharing when a provider is set up in
              Settings.
            </EmptyDescription>
          </EmptyHeader>
          {isOwner ? (
            <EmptyContent>
              <Button variant="outline" onClick={() => setEditing(true)}>
                Write one
              </Button>
            </EmptyContent>
          ) : null}
        </Empty>
      </div>
    );
  }

  return (
    <div className="grid min-h-0 flex-1 content-start gap-5 overflow-y-auto p-4">
      {editing ? (
        <SummaryEditor onDone={() => setEditing(false)} />
      ) : item.summary ? (
        <section className="grid gap-3">
          <p className="text-sm leading-relaxed text-pretty whitespace-pre-line">
            {item.summary}
          </p>
          <div className="-ms-2 flex gap-1">
            <Button
              variant="ghost"
              size="sm"
              onClick={() => void copy(item.summary ?? "")}
            >
              {copied ? <CheckIcon /> : <CopyIcon />}
              {copied ? "Copied" : "Copy"}
            </Button>
            {isOwner ? (
              <Button
                variant="ghost"
                size="sm"
                onClick={() => setEditing(true)}
              >
                <PencilIcon />
                Edit
              </Button>
            ) : null}
          </div>
        </section>
      ) : null}
      {item.chapters.length > 0 ? (
        <section className="grid gap-2">
          <h2 className="text-sm font-bold">Chapters</h2>
          <ChapterList chapters={item.chapters} />
        </section>
      ) : null}
    </div>
  );
}
