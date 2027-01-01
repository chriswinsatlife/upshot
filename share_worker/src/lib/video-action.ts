import { z } from "zod"

// Share one contract across author edits, previously stored links and playback.
export const videoActionSchema = z.object({
  label: z.string().trim().min(1).max(64),
  url: z.string().trim().max(2048).url().transform((value, context) => {
    const link = new URL(value)
    if (link.protocol !== "https:" || link.username || link.password || link.href.length > 2048) {
      context.addIssue({ code: "custom", message: "Use an HTTPS destination without credentials." })
      return z.NEVER
    }
    return link.href
  }),
})
export type VideoAction = z.infer<typeof videoActionSchema>
