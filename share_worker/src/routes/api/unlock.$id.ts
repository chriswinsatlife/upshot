import { createFileRoute } from "@tanstack/react-router";
import { z } from "zod";
import {
  isRateLimited,
  isSameOrigin,
  passwordCookie,
  passwordMatches,
} from "@/lib/access.server";
import { json, optionsResponse } from "@/lib/api.server";
import { ensureSchema, getUploadById } from "@/lib/uploads.server";

const passwordSchema = z.object({ password: z.string().min(1).max(200) });

export const Route = createFileRoute("/api/unlock/$id")({
  server: {
    handlers: {
      POST: async ({ params, request }) => {
        if (!isSameOrigin(request)) return json({ error: "Forbidden" }, 403);
        await ensureSchema();
        const upload = await getUploadById(params.id);
        if (upload?.access !== "password") {
          return json({ error: "Upload not found" }, 404);
        }
        if (await isRateLimited(request, `unlock:${upload.id}`, 10)) {
          return json({ error: "Too many attempts. Try again later." }, 429);
        }
        const parsed = passwordSchema.safeParse(
          await request.json().catch(() => null),
        );
        if (
          !parsed.success ||
          !(await passwordMatches(parsed.data.password, upload.passwordHash))
        ) {
          return json({ error: "That password is not correct" }, 401);
        }
        return json(
          { unlocked: true },
          { headers: { "set-cookie": await passwordCookie(upload) } },
        );
      },
      OPTIONS: () => optionsResponse(),
    },
  },
});
