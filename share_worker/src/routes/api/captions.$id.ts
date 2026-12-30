import { createFileRoute } from "@tanstack/react-router";
import { withShareAccess } from "@/lib/access.server";
import { json, optionsResponse, withCors } from "@/lib/api.server";
import { transcriptToVtt } from "@/lib/transcript";
import { getTranscript } from "@/lib/uploads.server";

export const Route = createFileRoute("/api/captions/$id")({
  server: {
    handlers: {
      GET: ({ params, request }) =>
        withShareAccess(request, params.id, async ({ upload, settings }) => {
          const transcript = settings.transcript
            ? await getTranscript(upload)
            : null;
          if (!transcript) return json({ error: "No captions" }, 404);
          return withCors(
            new Response(transcriptToVtt(transcript), {
              headers: {
                "content-type": "text/vtt; charset=utf-8",
                "cache-control": "private, no-cache",
                "x-robots-tag": "noindex",
              },
            }),
          );
        }),
      OPTIONS: () => optionsResponse(),
    },
  },
});
