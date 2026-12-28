import { createFileRoute } from "@tanstack/react-router"
import { createServerFn } from "@tanstack/react-start"
import { getAuthor } from "@/lib/uploads.server"

const loadAuthor = createServerFn({ method: "GET" }).handler(() => getAuthor())

export const Route = createFileRoute("/")({
  loader: () => loadAuthor(),
  component: HomePage,
})

function HomePage() {
  const author = Route.useLoaderData()

  return (
    <main className="flex h-dvh w-full flex-col items-center justify-center bg-neutral-100">
      <h1 className="text-xl font-semibold text-neutral-900">Upshot Cloud</h1>
      {author && (
        <p className="mt-1 text-sm text-neutral-500">
          Shared by {author.name}
        </p>
      )}
    </main>
  )
}
