import { createFileRoute } from "@tanstack/react-router";
import { env } from "cloudflare:workers";
import { z } from "zod";
import {
  clearOwnerCookie,
  isOwnerCode,
  isRateLimited,
  isSameOrigin,
  ownerCode,
  ownerCookie,
} from "@/lib/access.server";
import {
  hasBearerToken,
  json,
  optionsResponse,
  securelyEqual,
} from "@/lib/api.server";
import { safeRedirectPath } from "@/lib/auth.server";
import { ensureSchema } from "@/lib/uploads.server";

const tokenSchema = z.object({ token: z.string().trim().min(1).max(200) });

export const Route = createFileRoute("/api/owner")({
  server: {
    handlers: {
      GET: async ({ request }) => {
        const parameters = new URL(request.url).searchParams;
        const headers = new Headers({
          location: safeRedirectPath(parameters.get("next")),
        });
        if (await isOwnerCode(parameters.get("code") ?? "")) {
          headers.append("set-cookie", await ownerCookie());
        }
        return new Response(null, { status: 302, headers });
      },

      POST: async ({ request }) => {
        const url = new URL(request.url);
        if (await hasBearerToken(request, env.UPLOAD_TOKEN)) {
          const link = new URL("/api/owner", url.origin);
          link.searchParams.set("code", await ownerCode());
          link.searchParams.set(
            "next",
            safeRedirectPath(url.searchParams.get("next")),
          );
          return json({ url: link.toString() });
        }

        if (!isSameOrigin(request)) return json({ error: "Forbidden" }, 403);
        await ensureSchema();
        if (await isRateLimited(request, "owner", 10)) {
          return json({ error: "Too many attempts. Try again later." }, 429);
        }
        const parsed = tokenSchema.safeParse(
          await request.json().catch(() => null),
        );
        if (
          !parsed.success ||
          !(await securelyEqual(parsed.data.token, env.UPLOAD_TOKEN))
        ) {
          return json({ error: "The upload token is not correct" }, 401);
        }
        return json(
          { owner: true },
          { headers: { "set-cookie": await ownerCookie() } },
        );
      },

      DELETE: ({ request }) =>
        isSameOrigin(request)
          ? json(
              { owner: false },
              { headers: { "set-cookie": clearOwnerCookie() } },
            )
          : json({ error: "Forbidden" }, 403),

      OPTIONS: () => optionsResponse(),
    },
  },
});
