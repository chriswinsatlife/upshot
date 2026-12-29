/** Emoji shown directly on the reaction bar. */
export const REACTION_EMOJI = ["❤️", "👍", "🔥", "👏", "🙌", "👀"] as const;

/** Emoji revealed on the bar by the smiley button. */
export const MORE_REACTION_EMOJI = [
  "😂",
  "😮",
  "🎉",
  "🤔",
  "💡",
  "✅",
] as const;

export const ALLOWED_REACTIONS: ReadonlySet<string> = new Set([
  ...REACTION_EMOJI,
  ...MORE_REACTION_EMOJI,
]);
