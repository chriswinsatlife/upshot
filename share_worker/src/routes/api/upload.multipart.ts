import { createFileRoute } from "@tanstack/react-router";
import { optionsResponse } from "@/lib/api.server";
import { startUpload } from "@/lib/start-upload.server";

export const Route = createFileRoute("/api/upload/multipart")({
  server: {
    handlers: {
      POST: ({ request }) => startUpload(request, false),
      OPTIONS: () => optionsResponse(),
    },
  },
});
