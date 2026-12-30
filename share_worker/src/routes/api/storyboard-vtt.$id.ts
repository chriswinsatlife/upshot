import { createFileRoute } from "@tanstack/react-router";
import { withShareAccess } from "@/lib/access.server";
import { json, optionsResponse, withCors } from "@/lib/api.server";
import { readStoryboardMeta, storyboardToVtt } from "@/lib/storyboard";

export const Route = createFileRoute("/api/storyboard-vtt/$id")({
  server: {
    handlers: {
      GET: ({ params, request }) =>
        withShareAccess(request, params.id, ({ upload }) => {
          const meta = readStoryboardMeta(upload.storyboardMeta);
          if (!upload.storyboardKey || !meta) {
            return json({ error: "No storyboard" }, 404);
          }
          const sprite = `${new URL(request.url).origin}/api/storyboard/${upload.id}`;
          return withCors(
            new Response(storyboardToVtt(meta, sprite, upload.duration), {
              headers: {
                "content-type": "text/vtt; charset=utf-8",
                "cache-control": "private, no-cache",
              },
            }),
          );
        }),
      OPTIONS: () => optionsResponse(),
    },
  },
});
