import {
  CornerDownRightIcon,
  EllipsisIcon,
  PencilIcon,
  Trash2Icon,
} from "lucide-react";
import { useEffect, useMemo, useRef, useState } from "react";
import { CommentComposer } from "./comment-composer";
import { CommentIcon } from "./comment-icon";
import { PersonAvatar } from "./person-avatar";
import type { Comment } from "@/db/schema";
import { Button } from "@/kobra/ui/button";
import {
  DropdownMenu,
  DropdownMenuContent,
  DropdownMenuItem,
  DropdownMenuTrigger,
} from "@/kobra/ui/dropdown-menu";
import {
  Empty,
  EmptyDescription,
  EmptyHeader,
  EmptyMedia,
  EmptyTitle,
} from "@/kobra/ui/empty";
import { Skeleton } from "@/kobra/ui/skeleton";
import { Textarea } from "@/kobra/ui/textarea";
import { formatDuration, formatTimeAgo } from "@/lib/format";
import { useSeek } from "@/lib/player";
import { useShare } from "@/lib/use-share";
import { cn } from "@/lib/utils";

function CommentText({ text }: { text: string }) {
  const parts = text.split(/(https?:\/\/[^\s<>"']+)/g);
  return (
    <p className="text-sm leading-normal break-words whitespace-pre-wrap">
      {parts.map((part, index) =>
        index % 2 === 1 ? (
          <a
            key={index}
            href={part}
            target="_blank"
            rel="noreferrer nofollow"
            className="underline underline-offset-4"
          >
            {part}
          </a>
        ) : (
          part
        ),
      )}
    </p>
  );
}

function CommentMedia({ comment }: { comment: Comment }) {
  const address = `/api/comment-media/${comment.uploadId}/${comment.id}`;
  return comment.mediaType === "audio" ? (
    <audio
      controls
      preload="metadata"
      src={address}
      className="mt-1.5 h-9 w-full"
    />
  ) : (
    <video
      controls
      playsInline
      preload="metadata"
      src={address}
      className="mt-1.5 aspect-video w-full rounded-lg bg-black"
    />
  );
}

function EditForm({
  comment,
  onDone,
}: {
  comment: Comment;
  onDone: () => void;
}) {
  const { editComment } = useShare();
  const [text, setText] = useState(comment.text);
  const [saving, setSaving] = useState(false);
  return (
    <form
      className="mt-1.5 grid gap-2"
      onSubmit={(event) => {
        event.preventDefault();
        setSaving(true);
        void editComment(comment.id, text.trim()).then((saved) => {
          setSaving(false);
          if (saved) onDone();
        });
      }}
    >
      <Textarea
        autoFocus
        aria-label="Edit comment"
        maxLength={2000}
        value={text}
        onChange={(event) => setText(event.target.value)}
      />
      <div className="flex justify-end gap-2">
        <Button type="button" size="sm" variant="ghost" onClick={onDone}>
          Cancel
        </Button>
        <Button
          type="submit"
          size="sm"
          loading={saving}
          disabled={!text.trim()}
        >
          Save
        </Button>
      </div>
    </form>
  );
}

function CommentEntry({
  comment,
  highlighted,
  onReply,
}: {
  comment: Comment;
  highlighted: boolean;
  onReply?: () => void;
}) {
  const { participant, isOwner, canParticipate, deleteComment } = useShare();
  const seek = useSeek();
  const [editing, setEditing] = useState(false);
  const element = useRef<HTMLDivElement>(null);
  const isOwn = participant?.sub === comment.viewerId;
  const { timestamp } = comment;

  useEffect(() => {
    if (highlighted) {
      element.current?.scrollIntoView({ block: "center", behavior: "smooth" });
    }
  }, [highlighted]);

  return (
    <div
      ref={element}
      className={cn(
        "group/comment -mx-2 flex gap-2.5 rounded-lg px-2 py-2 transition-colors duration-500",
        highlighted && "bg-muted",
      )}
    >
      <PersonAvatar
        size="sm"
        person={{ name: comment.authorName, avatar: comment.authorAvatar }}
      />
      <div className="min-w-0 flex-1">
        <div className="flex h-6 items-center gap-1.5">
          <span className="truncate text-sm font-medium">
            {comment.authorName}
          </span>
          <span className="shrink-0 text-[0.8125rem] text-muted-foreground">
            {formatTimeAgo(comment.createdAt)}
          </span>
          <span className="ms-auto flex items-center">
            {isOwn || isOwner ? (
              <DropdownMenu>
                <DropdownMenuTrigger
                  render={
                    <Button
                      variant="ghost"
                      size="icon-xs"
                      aria-label="Comment actions"
                    />
                  }
                >
                  <EllipsisIcon />
                </DropdownMenuTrigger>
                <DropdownMenuContent align="end">
                  {isOwn && comment.text ? (
                    <DropdownMenuItem onClick={() => setEditing(true)}>
                      <PencilIcon />
                      Edit
                    </DropdownMenuItem>
                  ) : null}
                  <DropdownMenuItem
                    variant="destructive"
                    onClick={() => void deleteComment(comment.id)}
                  >
                    <Trash2Icon />
                    Delete
                  </DropdownMenuItem>
                </DropdownMenuContent>
              </DropdownMenu>
            ) : null}
            {timestamp === null ? null : (
              <Button
                variant="ghost"
                size="xs"
                className="-me-2"
                aria-label={`Play from ${formatDuration(timestamp)}`}
                onClick={() => seek(timestamp)}
              >
                <span className="font-mono tabular-nums">
                  {formatDuration(timestamp)}
                </span>
              </Button>
            )}
          </span>
        </div>
        {editing ? (
          <EditForm comment={comment} onDone={() => setEditing(false)} />
        ) : (
          <>
            {comment.text ? <CommentText text={comment.text} /> : null}
            {comment.mediaKey ? <CommentMedia comment={comment} /> : null}
          </>
        )}
        {onReply && canParticipate && !editing ? (
          <Button
            variant="ghost"
            size="xs"
            className="-ms-2 mt-1"
            onClick={onReply}
          >
            <CornerDownRightIcon className="text-muted-foreground" />
            <span className="text-muted-foreground">Reply</span>
          </Button>
        ) : null}
      </div>
    </div>
  );
}

export function CommentsPanel({
  highlightedId,
  composerRef,
}: {
  highlightedId: string | null;
  composerRef: React.Ref<HTMLTextAreaElement>;
}) {
  const { comments, loading, canParticipate } = useShare();
  const [replyingTo, setReplyingTo] = useState<string | null>(null);
  const [sentId, setSentId] = useState<string | null>(null);

  const shownId = sentId ?? highlightedId;
  useEffect(() => setSentId(null), [highlightedId]);

  const threads = useMemo(
    () =>
      comments
        .filter((comment) => comment.parentId === null)
        .sort((a, b) => (a.timestamp ?? Infinity) - (b.timestamp ?? Infinity))
        .map((comment) => ({
          comment,
          replies: comments.filter((entry) => entry.parentId === comment.id),
        })),
    [comments],
  );

  return (
    <div className="flex min-h-0 flex-1 flex-col">
      <div className="flex min-h-0 flex-1 flex-col overflow-y-auto px-4 py-2">
        {loading ? (
          <div className="grid gap-4 py-2">
            {[0, 1, 2].map((row) => (
              <div key={row} className="flex gap-2.5">
                <span className="size-6 overflow-hidden rounded-full">
                  <Skeleton className="size-full" />
                </span>
                <div className="grid flex-1 gap-2">
                  <Skeleton className="h-4 w-1/3" />
                  <Skeleton className="h-4 w-5/6" />
                </div>
              </div>
            ))}
          </div>
        ) : null}
        {!loading && threads.length === 0 ? (
          <Empty>
            <EmptyHeader>
              <EmptyMedia variant="icon">
                <CommentIcon />
              </EmptyMedia>
              <EmptyTitle>Be the first to comment</EmptyTitle>
              <EmptyDescription>
                <span className="max-lg:hidden">
                  Press{" "}
                  <kbd className="rounded-md border bg-muted px-1.5 py-0.5 font-sans text-xs">
                    C
                  </kbd>{" "}
                  or use the box below.
                </span>
              </EmptyDescription>
            </EmptyHeader>
          </Empty>
        ) : null}
        {threads.map(({ comment, replies }) => (
          <article key={comment.id} className="py-1">
            <CommentEntry
              comment={comment}
              highlighted={comment.id === shownId}
              onReply={() => setReplyingTo(comment.id)}
            />
            {replies.length > 0 || replyingTo === comment.id ? (
              <div className="ms-8">
                {replies.map((reply) => (
                  <CommentEntry
                    key={reply.id}
                    comment={reply}
                    highlighted={reply.id === shownId}
                  />
                ))}
                {replyingTo === comment.id ? (
                  <div className="py-2">
                    <CommentComposer
                      autoFocus
                      parentId={comment.id}
                      onDone={() => setReplyingTo(null)}
                      onSent={(sent) => setSentId(sent.id)}
                    />
                  </div>
                ) : null}
              </div>
            ) : null}
          </article>
        ))}
      </div>
      {canParticipate ? (
        <div className="p-4 pt-2">
          <CommentComposer
            inputRef={composerRef}
            onSent={(comment) => setSentId(comment.id)}
          />
        </div>
      ) : null}
    </div>
  );
}
