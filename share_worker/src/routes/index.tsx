import { createFileRoute } from "@tanstack/react-router";
import { createServerFn } from "@tanstack/react-start";
import { getAuthor } from "@/lib/uploads.server";

const loadAuthor = createServerFn({ method: "GET" }).handler(() => getAuthor());

export const Route = createFileRoute("/")({
  loader: () => loadAuthor(),
  component: HomePage,
});

function HomePage() {
  const author = Route.useLoaderData();
  return (
    <main className="flex min-h-svh flex-col items-center justify-center gap-1 bg-(--shell-canvas) p-4 text-center">
      <h1 className="text-lg font-bold">Upshot Cloud</h1>
      {author ? (
        <p className="text-sm text-muted-foreground">{author.name}</p>
      ) : null}
    </main>
  );
}
