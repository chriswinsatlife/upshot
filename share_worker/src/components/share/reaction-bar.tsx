import { MessageSquareIcon, SmileIcon } from "lucide-react";
import { useState } from "react";
import { Button } from "@/kobra/ui/button";
import { Separator } from "@/kobra/ui/separator";
import { usePlayer } from "@/lib/player";
import { MORE_REACTION_EMOJI, REACTION_EMOJI } from "@/lib/reactions";
import { useShare } from "@/lib/use-share";

interface Burst {
  id: number;
  emoji: string;
}

function EmojiButton({
  emoji,
  bursts,
  onReact,
  onBurstEnd,
}: {
  emoji: string;
  bursts: Array<Burst>;
  onReact: () => void;
  onBurstEnd: (id: number) => void;
}) {
  const { needsSignIn } = useShare();
  return (
    <button
      type="button"
      aria-label={`React with ${emoji}`}
      disabled={needsSignIn}
      className="relative grid h-10 place-items-center rounded-full text-2xl leading-none transition-[background-color,scale] duration-150 outline-none hover:bg-muted focus-visible:ring-3 focus-visible:ring-ring/50 active:scale-90 disabled:opacity-50 max-sm:flex-1 sm:w-10"
      onClick={onReact}
    >
      {emoji}
      {bursts
        .filter((burst) => burst.emoji === emoji)
        .map((burst) => (
          <span
            key={burst.id}
            aria-hidden
            className="reaction-burst pointer-events-none absolute inset-0 grid place-items-center"
            onAnimationEnd={() => onBurstEnd(burst.id)}
          >
            {emoji}
          </span>
        ))}
    </button>
  );
}

export function ReactionBar({ onComment }: { onComment: () => void }) {
  const { canReact, canComment, addReaction } = useShare();
  const player = usePlayer();
  const [bursts, setBursts] = useState<Array<Burst>>([]);
  const [expanded, setExpanded] = useState(false);
  const shown = expanded
    ? [...REACTION_EMOJI, ...MORE_REACTION_EMOJI]
    : REACTION_EMOJI;

  if (!canReact && !canComment) return null;
  return (
    <div className="flex items-center rounded-2xl border bg-background p-1.5 max-sm:w-full max-sm:flex-col max-sm:items-stretch max-sm:gap-1.5 sm:gap-1 sm:rounded-full">
      {canReact ? (
        <div className="flex items-center max-sm:flex-wrap sm:gap-1 sm:ps-1">
          {shown.map((emoji) => (
            <EmojiButton
              key={emoji}
              emoji={emoji}
              bursts={bursts}
              onReact={() => {
                setBursts((list) => [
                  ...list,
                  { id: performance.now(), emoji },
                ]);
                void addReaction(emoji, player.time());
              }}
              onBurstEnd={(id) =>
                setBursts((list) => list.filter((burst) => burst.id !== id))
              }
            />
          ))}
          <Button
            variant="ghost"
            size="icon-lg"
            rounded
            aria-label={expanded ? "Fewer emoji" : "More emoji"}
            aria-expanded={expanded}
            onClick={() => setExpanded(!expanded)}
          >
            <SmileIcon />
          </Button>
        </div>
      ) : null}
      {canReact && canComment ? (
        <Separator
          orientation="vertical"
          className="mx-1.5 h-5 data-[orientation=vertical]:self-center max-sm:hidden"
        />
      ) : null}
      {canComment ? (
        <Button size="lg" rounded onClick={onComment}>
          <MessageSquareIcon data-icon="inline-start" />
          Comment
        </Button>
      ) : null}
    </div>
  );
}
