import { createFileRoute } from "@tanstack/react-router";
import { withShareAccess } from "@/lib/access.server";
import { optionsResponse } from "@/lib/api.server";
import { serveFile } from "@/lib/media-response.server";

export const Route = createFileRoute("/api/media/$id")({
  server: {
    handlers: {
      GET: ({ params, request }) =>
        withShareAccess(request, params.id, ({ upload }) =>
          serveFile(request, upload, upload.r2Key, upload.contentType),
        ),
      OPTIONS: () => optionsResponse(),
    },
  },
});
