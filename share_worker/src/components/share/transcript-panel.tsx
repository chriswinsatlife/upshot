import {
  CheckIcon,
  CopyIcon,
  PencilIcon,
  SearchIcon,
  XIcon,
} from "lucide-react";
import { useEffect, useMemo, useRef, useState } from "react";
import type { TranscriptCue, TranscriptWord } from "@/lib/transcript";
import { Button } from "@/kobra/ui/button";
import {
  InputGroup,
  InputGroupAddon,
  InputGroupButton,
  InputGroupInput,
} from "@/kobra/ui/input-group";
import { Textarea } from "@/kobra/ui/textarea";
import { formatDuration } from "@/lib/format";
import { usePlayerValue, useSeek } from "@/lib/player";
import { transcriptToText } from "@/lib/transcript";
import { useCopy } from "@/lib/use-copy";
import { useShare } from "@/lib/use-share";
import { cn } from "@/lib/utils";

const RESUME_SCROLL_MS = 4000;

function Highlighted({ text, query }: { text: string; query: string }) {
  if (!query) return text;
  const pattern = query.replace(/[.*+?^${}()|[\]\\]/g, "\\$&");
  return text.split(new RegExp(`(${pattern})`, "gi")).map((part, index) =>
    index % 2 === 1 ? (
      <mark
        key={index}
        className="rounded-sm bg-foreground px-0.5 text-background"
      >
        {part}
      </mark>
    ) : (
      part
    ),
  );
}

function SpokenWords({ words }: { words: Array<TranscriptWord> }) {
  const spoken = usePlayerValue((seconds) =>
    words.findLastIndex((word) => seconds >= word.start),
  );
  return words.map((word, index) => (
    <span
      key={word.start}
      className={cn(
        "transition-colors duration-150",
        index > spoken && "text-muted-foreground",
      )}
    >
      {index === 0 ? word.text.trimStart() : word.text}
    </span>
  ));
}

function LineEditor({
  cue,
  index,
  onDone,
}: {
  cue: TranscriptCue;
  index: number;
  onDone: () => void;
}) {
  const { save } = useShare();
  const [text, setText] = useState(cue.text);
  const finish = async () => {
    const next = text.trim();
    if (
      next &&
      next !== cue.text &&
      !(await save({ cue: { index, text: next } }))
    )
      return;
    onDone();
  };
  return (
    <Textarea
      autoFocus
      aria-label="Transcript line"
      maxLength={2000}
      value={text}
      onChange={(event) => setText(event.target.value)}
      onBlur={() => void finish()}
      onKeyDown={(event) => {
        if (event.key === "Escape") onDone();
        if (event.key === "Enter" && !event.shiftKey) {
          event.preventDefault();
          void finish();
        }
      }}
    />
  );
}

export function TranscriptPanel() {
  const { item, isOwner } = useShare();
  const seek = useSeek();
  const { copied, copy } = useCopy();
  const [query, setQuery] = useState("");
  const [editing, setEditing] = useState<number | null>(null);
  const list = useRef<HTMLOListElement>(null);
  const scrolledAt = useRef(0);
  const transcript = item.transcript;
  const cues = useMemo(() => transcript?.cues ?? [], [transcript]);
  const active = usePlayerValue((seconds) =>
    cues.findIndex((cue) => seconds >= cue.start && seconds < cue.end),
  );

  const term = query.trim();
  const shown = cues
    .map((cue, index) => ({ cue, index }))
    .filter(({ cue }) => cue.text.toLowerCase().includes(term.toLowerCase()));

  useEffect(() => {
    const container = list.current;
    if (!container || active < 0 || term || editing !== null) return;
    if (Date.now() - scrolledAt.current < RESUME_SCROLL_MS) return;
    const row = container.querySelector<HTMLElement>(`[data-line="${active}"]`);
    if (!row) return;
    container.scrollTo({
      top: row.offsetTop - container.clientHeight / 2 + row.offsetHeight / 2,
      behavior: "smooth",
    });
  }, [active, term, editing]);

  if (!transcript) return null;
  const current = cues.at(active);
  const words =
    active >= 0 && current && !term
      ? transcript.words?.filter(
          (word) =>
            word.start >= current.start - 0.001 &&
            word.start < current.end - 0.001,
        )
      : undefined;
  // Never replace an edited line with stale or neighboring word timings.
  const normalized = (text: string) => text.trim().replace(/\s+/g, " ");
  const highlight =
    current &&
    words?.length &&
    normalized(words.map((word) => word.text).join("")) ===
      normalized(current.text);

  return (
    <div className="flex min-h-0 flex-1 flex-col">
      <div className="flex items-center gap-2 px-4 pt-3 pb-1">
        <InputGroup>
          <InputGroupAddon>
            <SearchIcon />
          </InputGroupAddon>
          <InputGroupInput
            aria-label="Search the transcript"
            placeholder="Search"
            value={query}
            onChange={(event) => setQuery(event.target.value)}
          />
          {query ? (
            <InputGroupAddon align="inline-end">
              <span className="text-xs text-muted-foreground tabular-nums">
                {shown.length}
              </span>
              <InputGroupButton
                size="icon-xs"
                aria-label="Clear"
                onClick={() => setQuery("")}
              >
                <XIcon />
              </InputGroupButton>
            </InputGroupAddon>
          ) : null}
        </InputGroup>
        <Button
          variant="outline"
          size="icon"
          aria-label={copied ? "Copied" : "Copy transcript"}
          onClick={() => void copy(transcriptToText(transcript))}
        >
          {copied ? <CheckIcon /> : <CopyIcon />}
        </Button>
      </div>
      <ol
        ref={list}
        className="relative min-h-0 flex-1 overflow-y-auto px-2 py-2"
        onWheel={() => {
          scrolledAt.current = Date.now();
        }}
        onTouchMove={() => {
          scrolledAt.current = Date.now();
        }}
      >
        {shown.map(({ cue, index }) => (
          <li
            key={cue.start}
            data-line={index}
            className={cn(
              "group/line relative flex gap-3 rounded-lg px-2 transition-colors duration-150 hover:bg-muted/60",
              index === active && "bg-muted",
            )}
          >
            {editing === index ? (
              <div className="flex-1 py-2">
                <LineEditor
                  cue={cue}
                  index={index}
                  onDone={() => setEditing(null)}
                />
              </div>
            ) : (
              <>
                <button
                  type="button"
                  aria-current={index === active || undefined}
                  className="flex min-w-0 flex-1 gap-3 rounded-md py-2 text-start outline-none focus-visible:ring-3 focus-visible:ring-ring/50"
                  onClick={() => seek(cue.start)}
                >
                  <span className="w-10 shrink-0 pt-px font-mono text-xs leading-5 text-muted-foreground tabular-nums">
                    {formatDuration(cue.start)}
                  </span>
                  <span className="text-sm leading-relaxed text-pretty">
                    {index === active && highlight ? (
                      <SpokenWords words={words} />
                    ) : (
                      <Highlighted text={cue.text} query={term} />
                    )}
                  </span>
                </button>
                {isOwner ? (
                  <Button
                    variant="ghost"
                    size="icon-xs"
                    aria-label="Edit line"
                    className="mt-1.5 opacity-0 group-hover/line:opacity-100 focus-visible:opacity-100"
                    onClick={() => setEditing(index)}
                  >
                    <PencilIcon />
                  </Button>
                ) : null}
              </>
            )}
          </li>
        ))}
        {shown.length === 0 ? (
          <li className="px-2 py-8 text-center text-sm text-muted-foreground">
            No matches
          </li>
        ) : null}
      </ol>
    </div>
  );
}
