import { z } from "zod";

export const ACCESS_LEVELS = ["link", "password", "private"] as const;
export type AccessLevel = (typeof ACCESS_LEVELS)[number];

export const PLAYBACK_SPEEDS = [1, 1.25, 1.5, 2] as const;

export const shareSettingsSchema = z.object({
  comments: z.boolean(),
  reactions: z.boolean(),
  guests: z.boolean(),
  summary: z.boolean(),
  chapters: z.boolean(),
  transcript: z.boolean(),
  downloads: z.boolean(),
  speed: z.union([z.literal(1), z.literal(1.25), z.literal(1.5), z.literal(2)]),
});

export type ShareSettings = z.infer<typeof shareSettingsSchema>;

export function parseShareSettings(
  stored: string | null,
  defaults: { social: boolean; guests: boolean },
): ShareSettings {
  const fallback: ShareSettings = {
    comments: defaults.social,
    reactions: defaults.social,
    guests: defaults.guests,
    summary: true,
    chapters: true,
    transcript: true,
    downloads: true,
    speed: 1,
  };
  if (!stored) return fallback;
  try {
    const parsed = shareSettingsSchema.partial().safeParse(JSON.parse(stored));
    return parsed.success ? { ...fallback, ...parsed.data } : fallback;
  } catch {
    return fallback;
  }
}
