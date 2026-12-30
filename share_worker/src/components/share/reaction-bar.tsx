import { MessageSquareIcon } from "lucide-react";
import { useState } from "react";
import { Button } from "@/kobra/ui/button";
import { formatDuration } from "@/lib/format";
import { usePlayer, useWholeSecond } from "@/lib/player";
import { REACTION_EMOJI } from "@/lib/reactions";
import { useShare } from "@/lib/use-share";

interface Burst {
  id: number;
  emoji: string;
}

function CommentButton({ onComment }: { onComment: () => void }) {
  const second = useWholeSecond();
  return (
    <Button variant="outline" rounded onClick={onComment}>
      <MessageSquareIcon data-icon="inline-start" />
      Comment at
      <span className="font-mono tabular-nums">{formatDuration(second)}</span>
    </Button>
  );
}

export function ReactionBar({ onComment }: { onComment: () => void }) {
  const { reactions, canReact, canComment, needsSignIn, addReaction } =
    useShare();
  const player = usePlayer();
  const [bursts, setBursts] = useState<Array<Burst>>([]);

  const react = (emoji: string) => {
    const id = performance.now();
    setBursts((list) => [...list, { id, emoji }]);
    void addReaction(emoji, player.time());
  };
  const countOf = (emoji: string) =>
    reactions.filter((reaction) => reaction.emoji === emoji).length;
  const more = [
    ...new Set(
      reactions
        .map((reaction) => reaction.emoji)
        .filter((emoji) => !REACTION_EMOJI.some((known) => known === emoji)),
    ),
  ].slice(0, 4);

  if (!canReact && !canComment) return null;
  return (
    <div className="flex flex-wrap items-center justify-center gap-2">
      {canReact ? (
        <div className="flex items-center gap-0.5 rounded-full bg-background p-1 shadow-sm ring-1 ring-foreground/10">
          {[...REACTION_EMOJI, ...more].map((emoji) => {
            const total = countOf(emoji);
            return (
              <Button
                key={emoji}
                variant="ghost"
                rounded
                aria-label={`React with ${emoji}`}
                disabled={needsSignIn}
                className="relative gap-1 px-2 text-lg"
                onClick={() => react(emoji)}
              >
                {emoji}
                {total > 0 ? (
                  <span className="text-xs text-muted-foreground tabular-nums">
                    {total}
                  </span>
                ) : null}
                {bursts
                  .filter((burst) => burst.emoji === emoji)
                  .map((burst) => (
                    <span
                      key={burst.id}
                      aria-hidden
                      className="reaction-burst pointer-events-none absolute start-2 top-0 text-2xl"
                      onAnimationEnd={() =>
                        setBursts((list) =>
                          list.filter((entry) => entry.id !== burst.id),
                        )
                      }
                    >
                      {emoji}
                    </span>
                  ))}
              </Button>
            );
          })}
        </div>
      ) : null}
      {canComment ? <CommentButton onComment={onComment} /> : null}
    </div>
  );
}
