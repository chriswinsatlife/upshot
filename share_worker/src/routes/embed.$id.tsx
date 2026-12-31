import { createFileRoute, notFound } from "@tanstack/react-router";
import {
  MissingPage,
  PasswordPage,
  PrivatePage,
} from "@/components/share/closed-page";
import { EmbedPage } from "@/components/share/embed-page";
import { loadShare } from "@/lib/load-share";
import { shareMeta } from "@/lib/share-meta";

export const Route = createFileRoute("/embed/$id")({
  headers: () => ({ "Cache-Control": "private, no-store" }),
  loader: async ({ params }) => {
    const share = await loadShare({ data: params.id });
    if (!share) throw notFound();
    return share;
  },
  head: ({ loaderData }) => ({ meta: shareMeta(loaderData) }),
  component: EmbeddedItemPage,
  notFoundComponent: MissingPage,
});

function EmbeddedItemPage() {
  const share = Route.useLoaderData();
  if (share.status === "open")
    return <EmbedPage key={share.item.id} share={share} />;
  if (share.status === "password")
    return <PasswordPage key={share.id} id={share.id} />;
  return <PrivatePage />;
}
