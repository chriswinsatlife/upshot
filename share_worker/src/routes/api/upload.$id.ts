import { createFileRoute } from "@tanstack/react-router";
import { env } from "cloudflare:workers";
import { json, optionsResponse, protectedApi } from "@/lib/api.server";
import {
  deleteUpload,
  ensureSchema,
  getUploadById,
} from "@/lib/uploads.server";

export const Route = createFileRoute("/api/upload/$id")({
  server: {
    handlers: {
      DELETE: async ({ params, request }) =>
        protectedApi(request, env.UPLOAD_TOKEN, async () => {
          await ensureSchema();

          const upload = await getUploadById(params.id);
          if (!upload) {
            return json({ error: "Upload not found" }, 404);
          }

          await deleteUpload(upload);

          return json({ deleted: true });
        }),

      OPTIONS: () => optionsResponse(),
    },
  },
});
