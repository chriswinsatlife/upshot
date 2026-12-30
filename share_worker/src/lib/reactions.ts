export const REACTION_EMOJI = ["❤️", "👍", "🔥", "👏", "🙌", "👀"] as const;
export const MORE_REACTION_EMOJI = [
  "😂",
  "😮",
  "🎉",
  "🤔",
  "💡",
  "✅",
] as const;

export function isEmoji(value: string): boolean {
  return /^\p{RGI_Emoji}$/v.test(value);
}
