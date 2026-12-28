import type { ReactNode } from "react";

const AVAILABLE_MEDIA_HEIGHT = "calc(100dvh - 9rem)";

export function SharePageLayout({
  header,
  mediaAspectRatio,
  media,
  belowMedia,
  sidebar,
}: {
  header: ReactNode;
  mediaAspectRatio: number;
  media: ReactNode;
  belowMedia?: ReactNode;
  sidebar?: ReactNode;
}) {
  return (
    <div className="flex min-h-dvh flex-col bg-neutral-50">
      {header}
      <main className="flex flex-1 flex-col gap-4 lg:flex-row lg:gap-6 lg:p-6">
        <div className="min-w-0 lg:flex-1">
          <div
            className="mx-auto overflow-hidden bg-neutral-100 ring-1 ring-neutral-200 lg:rounded-2xl"
            style={{
              aspectRatio: mediaAspectRatio,
              width: `min(100%, calc(${AVAILABLE_MEDIA_HEIGHT} * ${mediaAspectRatio}))`,
            }}
          >
            {media}
          </div>
          {belowMedia}
        </div>
        {sidebar && (
          <div
            className="flex max-h-[25rem] flex-col px-4 pb-4 lg:max-h-(--media-height) lg:w-100 lg:shrink-0 lg:p-0"
            style={{ "--media-height": AVAILABLE_MEDIA_HEIGHT } as React.CSSProperties}
          >
            {sidebar}
          </div>
        )}
      </main>
    </div>
  );
}
