import {
  ArrowUpIcon,
  ClockIcon,
  MicIcon,
  MonitorIcon,
  SquareIcon,
  VideoIcon,
  XIcon,
} from "lucide-react";
import { useEffect, useRef, useState } from "react";
import { SignInButtons } from "./account-menu";
import type { Comment } from "@/db/schema";
import type { RecordingSource } from "@/lib/use-recorder";
import { Button } from "@/kobra/ui/button";
import { Input } from "@/kobra/ui/input";
import {
  InputGroup,
  InputGroupAddon,
  InputGroupButton,
  InputGroupTextarea,
} from "@/kobra/ui/input-group";
import { formatDuration } from "@/lib/format";
import { usePlayer, useWholeSecond } from "@/lib/player";
import { useRecorder } from "@/lib/use-recorder";
import { useShare } from "@/lib/use-share";
import { cn } from "@/lib/utils";

const SOURCES: Array<{
  source: RecordingSource;
  label: string;
  Icon: typeof MicIcon;
}> = [
  { source: "voice", label: "Record voice", Icon: MicIcon },
  { source: "camera", label: "Record camera", Icon: VideoIcon },
  { source: "screen", label: "Record screen", Icon: MonitorIcon },
];

function StreamPreview({ stream }: { stream: MediaStream }) {
  const video = useRef<HTMLVideoElement>(null);
  useEffect(() => {
    if (video.current) video.current.srcObject = stream;
  }, [stream]);
  return (
    <video
      ref={video}
      autoPlay
      muted
      playsInline
      className="aspect-video w-full rounded-md bg-black object-contain"
    />
  );
}

export function CommentComposer({
  parentId = null,
  autoFocus = false,
  inputRef,
  onDone,
  onSent,
}: {
  parentId?: string | null;
  autoFocus?: boolean;
  inputRef?: React.Ref<HTMLTextAreaElement>;
  onDone?: () => void;
  onSent?: (comment: Comment) => void;
}) {
  const { item, author, participant, needsSignIn, addComment } = useShare();
  const player = usePlayer();
  const second = useWholeSecond();
  const { state, start, stop, reset } = useRecorder();
  const [text, setText] = useState("");
  const [name, setName] = useState("");
  const [pinned, setPinned] = useState(true);
  const [moment, setMoment] = useState<number | null>(null);
  const [sending, setSending] = useState(false);
  const [focused, setFocused] = useState(autoFocus);

  const form = useRef<HTMLFormElement>(null);

  useEffect(() => {
    if (!focused) return;
    const onPointerDown = (event: PointerEvent) => {
      if (!form.current?.contains(event.target as Node)) setFocused(false);
    };
    document.addEventListener("pointerdown", onPointerDown);
    return () => document.removeEventListener("pointerdown", onPointerDown);
  }, [focused]);

  if (needsSignIn) {
    return (
      <div className="grid gap-2">
        <SignInButtons />
      </div>
    );
  }

  const isReply = parentId !== null;
  const open = focused || text !== "" || state.status !== "idle";
  const prompt = isReply
    ? "Write a reply"
    : author && participant?.sub !== "owner"
      ? `Respond to ${author.name.split(" ")[0]}`
      : "Add a comment";
  const canPin = item.kind === "video" && !isReply;
  const time = moment ?? second;
  const recording = state.status === "finished" ? state.recording : null;
  const ready =
    (text.trim() !== "" || recording !== null) &&
    (participant !== null || name.trim() !== "");

  const submit = async () => {
    if (!ready || sending) return;
    setSending(true);
    const sent = await addComment({
      text: text.trim(),
      timestamp: canPin && pinned ? (moment ?? player.time()) : null,
      parentId,
      guestName: participant ? undefined : name.trim(),
      recording: recording ?? undefined,
    });
    setSending(false);
    if (!sent) return;
    onSent?.(sent);
    setText("");
    setMoment(null);
    reset();
    onDone?.();
  };
  const record = (source: RecordingSource) => {
    setMoment(player.time());
    player.pause();
    void start(source);
  };

  return (
    <form
      className="grid gap-2"
      onFocus={() => setFocused(true)}
      ref={form}
      onBlur={({ currentTarget, relatedTarget }) => {
        if (relatedTarget && !currentTarget.contains(relatedTarget)) {
          setFocused(false);
        }
      }}
      onSubmit={(event) => {
        event.preventDefault();
        void submit();
      }}
    >
      {participant || !open ? null : (
        <Input
          aria-label="Name"
          placeholder="Name"
          maxLength={60}
          autoComplete="name"
          value={name}
          onChange={(event) => setName(event.target.value)}
        />
      )}
      {state.status === "recording" ? (
        <div className="grid gap-2 rounded-lg border p-2">
          {state.source === "voice" ? null : (
            <StreamPreview stream={state.stream} />
          )}
          <div className="flex items-center gap-2 px-1">
            <span
              aria-hidden
              className="size-2 animate-pulse rounded-full bg-error"
            />
            <span className="flex-1 font-mono text-sm tabular-nums">
              {formatDuration(state.seconds)}
            </span>
            <Button type="button" size="sm" variant="ghost" onClick={reset}>
              Cancel
            </Button>
            <Button type="button" size="sm" onClick={stop}>
              <SquareIcon data-icon="inline-start" className="fill-current" />
              Stop
            </Button>
          </div>
        </div>
      ) : (
        <InputGroup className="h-auto flex-col">
          {recording ? (
            <div className="relative w-full p-2 pb-0">
              {recording.kind === "audio" ? (
                <audio controls src={recording.url} className="h-9 w-full" />
              ) : (
                <video
                  controls
                  src={recording.url}
                  className="aspect-video w-full rounded-md bg-black"
                />
              )}
              <Button
                type="button"
                variant="secondary"
                size="icon-xs"
                rounded
                aria-label="Remove recording"
                className="absolute end-0.5 top-0.5"
                onClick={reset}
              >
                <XIcon />
              </Button>
            </div>
          ) : null}
          <InputGroupTextarea
            ref={inputRef}
            autoFocus={autoFocus}
            aria-label={isReply ? "Reply" : "Comment"}
            placeholder={prompt}
            maxLength={2000}
            rows={1}
            className={cn(
              "field-sizing-content max-h-40",
              open ? "min-h-14" : "min-h-9",
            )}
            value={text}
            onFocus={() => setMoment((current) => current ?? player.time())}
            onBlur={() => {
              if (!text) setMoment(null);
            }}
            onChange={(event) => setText(event.target.value)}
            onKeyDown={(event) => {
              if (event.key === "Enter" && (event.metaKey || event.ctrlKey)) {
                event.preventDefault();
                void submit();
              }
              if (event.key === "Escape") onDone?.();
            }}
          />
          {open ? (
            <InputGroupAddon align="block-end">
              {canPin ? (
                <InputGroupButton
                  size="xs"
                  variant={pinned ? "secondary" : "ghost"}
                  aria-pressed={pinned}
                  aria-label="Pin to the current time"
                  onClick={() => setPinned(!pinned)}
                >
                  <ClockIcon />
                  <span className="font-mono tabular-nums">
                    {formatDuration(time)}
                  </span>
                </InputGroupButton>
              ) : null}
              {SOURCES.map(({ source, label, Icon }) => (
                <InputGroupButton
                  key={source}
                  size="icon-xs"
                  aria-label={label}
                  title={label}
                  disabled={state.status === "starting" || recording !== null}
                  onClick={() => record(source)}
                >
                  <Icon />
                </InputGroupButton>
              ))}
              <Button
                type="submit"
                size="icon-sm"
                rounded
                className="ms-auto"
                aria-label="Send"
                disabled={!ready}
                loading={sending}
              >
                <ArrowUpIcon />
              </Button>
            </InputGroupAddon>
          ) : null}
        </InputGroup>
      )}
      {state.status === "failed" ? (
        <p className="text-[0.8125rem] text-error">{state.message}</p>
      ) : null}
    </form>
  );
}
