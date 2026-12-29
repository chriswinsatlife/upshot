import { ChatCircleIcon, SmileyIcon } from "@phosphor-icons/react";
import { useState } from "react";
import type { ReactElement } from "react";
import type { AuthState } from "@/lib/use-auth";
import { SignInPopover } from "@/components/sign-in-popover";
import { MORE_REACTION_EMOJI, REACTION_EMOJI } from "@/lib/reactions";

const EMOJI_BUTTON =
  "flex size-9 cursor-pointer items-center justify-center rounded-lg text-xl leading-none transition-colors hover:bg-neutral-100 focus-visible:ring-2 focus-visible:ring-neutral-900/20 focus-visible:outline-none";

interface ReactionBarProps {
  auth: AuthState;
  onReact: (emoji: string) => void;
  onComment: () => void;
}

/**
 * Emoji that pin a reaction to the current moment, plus the way into the
 * Comments tab. A signed-out viewer gets the sign-in prompt instead.
 */
export function ReactionBar({ auth, onReact, onComment }: ReactionBarProps) {
  const [expanded, setExpanded] = useState(false);
  const signedOut = auth.user === null;

  const renderEmoji = (emoji: string) => {
    const button: ReactElement = (
      <button
        aria-label={`React with ${emoji}`}
        onClick={signedOut ? undefined : () => onReact(emoji)}
        className={EMOJI_BUTTON}
      >
        {emoji}
      </button>
    );
    return signedOut ? (
      <SignInPopover
        key={emoji}
        providers={auth.providers}
        title="Sign in to react"
        trigger={button}
      />
    ) : (
      <span key={emoji} className="contents">
        {button}
      </span>
    );
  };

  return (
    <div className="flex max-w-full items-center gap-2 rounded-xl border border-neutral-200 bg-white px-2 py-1.5">
      <div className="flex min-w-0 flex-wrap items-center justify-center gap-1">
        {REACTION_EMOJI.map(renderEmoji)}
        {expanded && MORE_REACTION_EMOJI.map(renderEmoji)}
        <button
          aria-label={expanded ? "Fewer emoji" : "More emoji"}
          aria-expanded={expanded}
          onClick={() => setExpanded((value) => !value)}
          className={`${EMOJI_BUTTON} text-neutral-700 ${expanded ? "bg-neutral-100" : ""}`}
        >
          <SmileyIcon size={20} />
        </button>
      </div>
      <span aria-hidden="true" className="h-6 w-px shrink-0 bg-neutral-200" />
      <button
        onClick={onComment}
        className="flex h-9 shrink-0 cursor-pointer items-center gap-2 rounded-lg bg-neutral-900 px-3.5 text-sm max-sm:px-2.5 font-medium text-white transition-colors hover:bg-neutral-800 focus-visible:ring-2 focus-visible:ring-neutral-900/30 focus-visible:ring-offset-2 focus-visible:outline-none"
      >
        <ChatCircleIcon size={16} weight="bold" />
        <span className="max-sm:sr-only">Comment</span>
      </button>
    </div>
  );
}
