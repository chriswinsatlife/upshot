import {
  CheckIcon,
  ClockIcon,
  PaperPlaneRightIcon,
  PencilSimpleIcon,
  TrashIcon,
  XIcon,
} from "@phosphor-icons/react";
import { useEffect, useMemo, useRef, useState } from "react";
import type { Comment, Reaction } from "@/db/schema";
import type { AuthState } from "@/lib/use-auth";
import type { ShareActivity } from "@/lib/use-share-activity";
import { SignInPopover } from "@/components/sign-in-popover";
import { formatDuration, formatTimeAgo } from "@/lib/format";

function Avatar({
  name,
  src,
  size = 32,
}: {
  name: string;
  src?: string | null;
  size?: number;
}) {
  return (
    <img
      src={
        src ||
        `https://api.dicebear.com/10.x/glyphs/svg?seed=${encodeURIComponent(name)}`
      }
      alt={name}
      className="shrink-0 rounded-full"
      style={{ width: size, height: size }}
    />
  );
}

interface CommentsPanelProps {
  /** Comments and reactions, shared with the player timeline. */
  activity: ShareActivity;
  /** Omit for media with no timeline (screenshots) — hides timestamp UI. */
  currentTime?: number;
  onSeek?: (time: number) => void;
  /** Shared auth state, resolved server-side. */
  auth: AuthState;
  /** Raised each time the viewer asks to write a comment. */
  focusRequest?: number;
  className?: string;
  style?: React.CSSProperties;
}

type ActivityItem =
  | { kind: "comment"; time: number | null; entry: Comment }
  | { kind: "reaction"; time: number; entry: Reaction };

const ROW_ACTION =
  "cursor-pointer p-1 text-neutral-500 transition-colors hover:text-neutral-900";

function SeekButton({
  time,
  onSeek,
}: {
  time: number;
  onSeek: (time: number) => void;
}) {
  return (
    <button
      onClick={() => onSeek(time)}
      className="shrink-0 cursor-pointer rounded bg-neutral-100 px-1.5 py-0.5 text-xs leading-4 text-neutral-700 tabular-nums transition-colors hover:bg-neutral-200"
    >
      {formatDuration(time)}
    </button>
  );
}

/**
 * The comments panel, ported from Bloom: timestamped comments that seek
 * the player, inline edit/delete for the viewer's own comments, and the
 * recording's emoji reactions in the same list, ordered by video time.
 * Identity is always the OAuth session — the parent only renders this
 * panel once auth is confirmed enabled, so posting always has a signed-in
 * user behind it; a signed-out viewer instead sees a sign-in prompt.
 */
export function CommentsPanel({
  activity,
  currentTime,
  onSeek,
  auth,
  focusRequest = 0,
  className,
  style,
}: CommentsPanelProps) {
  const { user } = auth;
  const hasTimeline = currentTime !== undefined;
  const { comments, reactions, loading } = activity;
  const [text, setText] = useState("");
  const [attachTimestamp, setAttachTimestamp] = useState(hasTimeline);
  const [submitting, setSubmitting] = useState(false);
  const [failed, setFailed] = useState(false);
  const [editingId, setEditingId] = useState<string | null>(null);
  const [editText, setEditText] = useState("");
  const inputRef = useRef<HTMLInputElement>(null);
  const editInputRef = useRef<HTMLInputElement>(null);

  // Focus edit input when editing starts
  useEffect(() => {
    if (editingId && editInputRef.current) {
      editInputRef.current.focus();
    }
  }, [editingId]);

  useEffect(() => {
    if (focusRequest > 0) inputRef.current?.focus();
  }, [focusRequest]);

  const items = useMemo<Array<ActivityItem>>(() => {
    const list: Array<ActivityItem> = [
      ...comments.map((entry) => ({
        kind: "comment" as const,
        time: entry.timestamp,
        entry,
      })),
      ...reactions.map((entry) => ({
        kind: "reaction" as const,
        time: entry.timestamp,
        entry,
      })),
    ];
    // Comments about the whole recording follow those pinned to a moment.
    return list.sort((a, b) =>
      a.time === b.time
        ? a.entry.createdAt.localeCompare(b.entry.createdAt)
        : (a.time ?? Infinity) - (b.time ?? Infinity),
    );
  }, [comments, reactions]);

  const handleSubmit = async () => {
    const trimmed = text.trim();
    if (!trimmed || submitting) return;

    setSubmitting(true);
    const saved = await activity.addComment(
      trimmed,
      attachTimestamp ? (currentTime ?? null) : null,
    );
    setFailed(!saved);
    if (saved) setText("");
    setSubmitting(false);
  };

  const handleEdit = async (commentId: string) => {
    const trimmed = editText.trim();
    if (!trimmed) return;
    if (await activity.editComment(commentId, trimmed)) {
      setEditingId(null);
      setEditText("");
    }
  };

  return (
    <div
      className={`flex flex-col overflow-hidden ${className ?? ""}`}
      style={style}
    >
      {/* Comments list */}
      <div className="min-h-0 flex-1 space-y-5 overflow-y-auto pb-4">
        {loading ? (
          <div className="flex items-center justify-center py-8">
            <div className="size-5 animate-spin rounded-full border-2 border-neutral-900 border-t-transparent" />
          </div>
        ) : items.length === 0 ? (
          <div className="py-8 text-center">
            <p className="text-sm text-neutral-500">
              No comments yet. Be the first!
            </p>
          </div>
        ) : (
          items.map(({ kind, entry: item }) => {
            const isOwn = user !== null && item.viewerId === user.id;

            if (kind === "reaction") {
              return (
                <div key={item.id} className="group flex items-center gap-3">
                  <Avatar
                    name={item.authorName}
                    src={item.authorAvatar}
                    size={32}
                  />
                  <span className="min-w-0 truncate text-sm font-medium text-neutral-900">
                    {item.authorName}
                  </span>
                  <span className="text-base leading-none">{item.emoji}</span>
                  <div className="ml-auto flex items-center gap-1">
                    {isOwn && (
                      <button
                        onClick={() => void activity.deleteReaction(item.id)}
                        className={`${ROW_ACTION} opacity-0 group-hover:opacity-100 focus-visible:opacity-100`}
                        title="Delete"
                      >
                        <TrashIcon size={12} />
                      </button>
                    )}
                    {onSeek && (
                      <SeekButton time={item.timestamp} onSeek={onSeek} />
                    )}
                  </div>
                </div>
              );
            }

            const isEditing = editingId === item.id;

            return (
              <div key={item.id} className="group flex gap-3">
                <Avatar
                  name={item.authorName}
                  src={item.authorAvatar}
                  size={32}
                />
                <div className="min-w-0 flex-1">
                  <div className="flex items-center gap-2">
                    <span className="min-w-0 truncate text-sm font-medium text-neutral-900">
                      {item.authorName}
                    </span>
                    <span className="shrink-0 text-xs text-neutral-500">
                      {formatTimeAgo(item.createdAt)}
                    </span>
                    <div className="ml-auto flex items-center gap-1">
                      {/* Edit / Delete actions (own comments only) */}
                      {isOwn && !isEditing && (
                        <div className="flex items-center opacity-0 transition-opacity group-hover:opacity-100 focus-within:opacity-100">
                          <button
                            onClick={() => {
                              setEditingId(item.id);
                              setEditText(item.text);
                            }}
                            className={ROW_ACTION}
                            title="Edit"
                          >
                            <PencilSimpleIcon size={12} />
                          </button>
                          <button
                            onClick={() => void activity.deleteComment(item.id)}
                            className={ROW_ACTION}
                            title="Delete"
                          >
                            <TrashIcon size={12} />
                          </button>
                        </div>
                      )}
                      {item.timestamp !== null && onSeek && (
                        <SeekButton time={item.timestamp} onSeek={onSeek} />
                      )}
                    </div>
                  </div>

                  {isEditing ? (
                    <div className="mt-1 flex items-center gap-2">
                      <input
                        ref={editInputRef}
                        value={editText}
                        onChange={(e) => setEditText(e.target.value)}
                        onKeyDown={(e) => {
                          if (e.key === "Enter") void handleEdit(item.id);
                          if (e.key === "Escape") {
                            setEditingId(null);
                            setEditText("");
                          }
                        }}
                        className="flex-1 rounded-lg border border-neutral-200 bg-neutral-50 px-2 py-1 text-sm transition-colors focus:border-neutral-400 focus:ring-2 focus:ring-neutral-900/10 focus:outline-none"
                      />
                      <button
                        onClick={() => void handleEdit(item.id)}
                        className={ROW_ACTION}
                        title="Save"
                      >
                        <CheckIcon size={14} />
                      </button>
                      <button
                        onClick={() => {
                          setEditingId(null);
                          setEditText("");
                        }}
                        className="cursor-pointer p-1 text-neutral-400 transition-colors hover:text-neutral-600"
                        title="Cancel"
                      >
                        <XIcon size={14} />
                      </button>
                    </div>
                  ) : (
                    <p className="mt-0.5 text-sm leading-relaxed text-pretty break-words text-neutral-700">
                      {item.text}
                    </p>
                  )}
                </div>
              </div>
            );
          })
        )}
      </div>

      {/* Comment input */}
      {!user ? (
        /* Signed out: the input row keeps its shape, and interacting
           with it opens the sign-in popover right where they typed. */
        <div className="shrink-0 pt-3 pb-1">
          <div className="flex items-center gap-3">
            <Avatar name="Guest" size={32} />
            <div className="min-w-0 flex-1">
              <SignInPopover
                providers={auth.providers}
                title="Sign in to comment"
                trigger={
                  // A real input's `readonly` placeholder doesn't render in
                  // WebKit, so this is a div styled to match instead.
                  <div className="w-full cursor-pointer rounded-lg border border-neutral-200 bg-white px-3 py-2 text-sm text-neutral-500 transition-colors hover:border-neutral-300">
                    Add a comment...
                  </div>
                }
              />
            </div>
          </div>
        </div>
      ) : (
        <div className="shrink-0 pt-3 pb-1">
          <div className="flex items-center gap-3">
            <Avatar name={user.name} src={user.avatar} size={32} />
            <div className="flex flex-1 items-center gap-2">
              <div className="relative flex-1">
                <input
                  ref={inputRef}
                  value={text}
                  onChange={(e) => setText(e.target.value)}
                  onKeyDown={(e) =>
                    e.key === "Enter" && !e.shiftKey && void handleSubmit()
                  }
                  placeholder="Add a comment..."
                  disabled={submitting}
                  className={`w-full rounded-lg border border-neutral-200 bg-white px-3 py-2 text-sm transition-colors placeholder:text-neutral-500 focus:border-neutral-400 focus:ring-2 focus:ring-neutral-900/10 focus:outline-none disabled:opacity-50 ${hasTimeline ? "pr-10" : ""}`}
                />
                {/* Timestamp toggle inside input */}
                {hasTimeline && (
                  <button
                    onClick={() => setAttachTimestamp((v) => !v)}
                    title={
                      attachTimestamp
                        ? `Timestamp at ${formatDuration(currentTime)} (click to remove)`
                        : "Attach current timestamp"
                    }
                    className={`absolute top-1/2 right-2 -translate-y-1/2 cursor-pointer rounded p-1 transition-colors ${
                      attachTimestamp
                        ? "bg-neutral-200 text-neutral-900"
                        : "text-neutral-400 hover:text-neutral-600"
                    }`}
                  >
                    <ClockIcon size={14} weight="bold" />
                  </button>
                )}
              </div>
              {hasTimeline && attachTimestamp && (
                <span className="font-mono text-xs whitespace-nowrap text-neutral-700">
                  @{formatDuration(currentTime)}
                </span>
              )}
              <button
                onClick={() => void handleSubmit()}
                disabled={!text.trim() || submitting}
                className="cursor-pointer rounded-lg p-2 text-neutral-900 transition-colors hover:bg-neutral-100 disabled:cursor-not-allowed disabled:opacity-30"
                title="Send"
              >
                <PaperPlaneRightIcon size={16} />
              </button>
            </div>
          </div>
          {failed && (
            <p role="alert" className="mt-2 pl-11 text-xs text-neutral-700">
              The comment was not saved. Send it again.
            </p>
          )}
        </div>
      )}
    </div>
  );
}
