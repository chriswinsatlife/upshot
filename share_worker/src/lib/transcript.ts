import { z } from "zod";

const finite = z.number().finite();

const cueSchema = z
  .object({ start: finite, end: finite, text: z.string().min(1) })
  .refine((cue) => cue.end > cue.start);
const wordSchema = z.object({
  text: z.string().min(1),
  start: finite,
  end: finite,
});

export type TranscriptCue = z.infer<typeof cueSchema>;
export type TranscriptWord = z.infer<typeof wordSchema>;

export interface Transcript {
  cues: Array<TranscriptCue>;
  words?: Array<TranscriptWord>;
}

function valid<T extends { start: number }>(
  schema: z.ZodType<T>,
  values: unknown,
): Array<T> {
  if (!Array.isArray(values)) return [];
  return values
    .flatMap((value) => {
      const parsed = schema.safeParse(value);
      return parsed.success ? [parsed.data] : [];
    })
    .sort((a, b) => a.start - b.start);
}

export function parseTranscript(raw: unknown): Transcript | null {
  if (typeof raw !== "object" || raw === null) return null;
  const candidate = raw as { cues?: unknown; words?: unknown };
  const cues = valid(cueSchema, candidate.cues);
  if (cues.length === 0) return null;
  const words = valid(wordSchema, candidate.words);
  return words.length > 0 ? { cues, words } : { cues };
}

function timestamp(seconds: number, separator: "." | ","): string {
  const total = Math.round(Math.max(0, seconds) * 1000);
  const part = (value: number, width = 2) => String(value).padStart(width, "0");
  const hours = Math.floor(total / 3_600_000);
  const minutes = Math.floor(total / 60_000) % 60;
  const wholeSeconds = Math.floor(total / 1000) % 60;
  return `${part(hours)}:${part(minutes)}:${part(wholeSeconds)}${separator}${part(total % 1000, 3)}`;
}

export function transcriptToVtt({ cues }: Transcript): string {
  const blocks = cues.map(
    (cue) =>
      `${timestamp(cue.start, ".")} --> ${timestamp(cue.end, ".")}\n${cue.text}`,
  );
  return `${["WEBVTT", ...blocks].join("\n\n")}\n`;
}

export function transcriptToSrt({ cues }: Transcript): string {
  const blocks = cues.map(
    (cue, index) =>
      `${index + 1}\n${timestamp(cue.start, ",")} --> ${timestamp(cue.end, ",")}\n${cue.text}`,
  );
  return `${blocks.join("\n\n")}\n`;
}

export function transcriptToText({ cues }: Transcript): string {
  return `${cues.map((cue) => cue.text.trim()).join("\n")}\n`;
}
