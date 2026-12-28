import { DropdownMenu } from "@cloudflare/kumo";
import type { ReactNode } from "react";
import type { Author } from "@/lib/uploads.server";
import type { AuthUser } from "@/lib/use-auth";

export function ShareHeader({
  title,
  author,
  details,
  actions,
  user,
  onSignOut,
}: {
  title: string;
  author: Author | null;
  details: Array<string>;
  actions: ReactNode;
  user: AuthUser | null;
  onSignOut: () => void;
}) {
  return (
    <header className="flex flex-wrap items-center justify-between gap-x-6 gap-y-3 border-b border-neutral-200 bg-white px-4 py-4 lg:px-6">
      <div className="flex min-w-0 flex-1 basis-64 items-center gap-3">
        {author?.avatar && (
          <img
            src={author.avatar}
            alt=""
            className="size-10 shrink-0 rounded-full"
          />
        )}
        <div className="min-w-0">
          <h1 className="text-xl leading-7 font-semibold text-balance break-words text-neutral-900">
            {title}
          </h1>
          <p className="text-sm text-neutral-500">
            {[author?.name, ...details].filter(Boolean).join(" · ")}
          </p>
        </div>
      </div>

      <div className="flex flex-wrap items-center gap-2">
        {actions}
        {user && (
          <DropdownMenu>
            <DropdownMenu.Trigger
              render={
                <button
                  className="cursor-pointer rounded-full transition-opacity hover:opacity-80 focus-visible:ring-2 focus-visible:ring-neutral-900/20 focus-visible:outline-none"
                  aria-label={`Signed in as ${user.name}`}
                >
                  <img
                    src={
                      user.avatar ||
                      `https://api.dicebear.com/10.x/glyphs/svg?seed=${encodeURIComponent(user.name)}`
                    }
                    alt=""
                    className="size-8 rounded-full"
                  />
                </button>
              }
            />
            <DropdownMenu.Content>
              <div className="px-3 py-1.5 text-xs text-neutral-500">
                Signed in as{" "}
                <span className="font-medium text-neutral-800">
                  {user.name}
                </span>
              </div>
              <DropdownMenu.Item onClick={onSignOut}>Sign out</DropdownMenu.Item>
            </DropdownMenu.Content>
          </DropdownMenu>
        )}
      </div>
    </header>
  );
}
