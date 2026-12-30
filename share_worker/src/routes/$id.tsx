import { createFileRoute, notFound } from "@tanstack/react-router";
import {
  MissingPage,
  PasswordPage,
  PrivatePage,
} from "@/components/share/closed-page";
import { SharePage } from "@/components/share/share-page";
import { loadShare } from "@/lib/load-share";
import { shareMeta } from "@/lib/share-meta";

export const Route = createFileRoute("/$id")({
  loader: async ({ params }) => {
    const share = await loadShare({ data: params.id });
    if (!share) throw notFound();
    return share;
  },
  head: ({ loaderData }) => ({ meta: shareMeta(loaderData) }),
  component: SharedItemPage,
  notFoundComponent: MissingPage,
});

function SharedItemPage() {
  const share = Route.useLoaderData();
  if (share.status === "open") return <SharePage share={share} />;
  if (share.status === "password") return <PasswordPage id={share.id} />;
  return <PrivatePage />;
}
