import { z } from "zod";

const chapterSchema = z.object({
  title: z.string().trim().min(1).max(200),
  start: z.number().finite().nonnegative(),
});

export const chaptersSchema = z.array(chapterSchema).max(100);
export type ChapterMark = z.infer<typeof chapterSchema>;

export interface Chapter extends ChapterMark {
  end: number;
}

export function parseChapters(
  stored: string | null,
  duration: number | null,
): Array<Chapter> {
  if (!stored) return [];
  try {
    const parsed = chaptersSchema.safeParse(JSON.parse(stored));
    if (!parsed.success) return [];
    const marks = parsed.data
      .filter((mark) => duration === null || mark.start < duration)
      .sort((a, b) => a.start - b.start);
    return marks.map((mark, index) => ({
      ...mark,
      end: marks.at(index + 1)?.start ?? duration ?? mark.start,
    }));
  } catch {
    return [];
  }
}
