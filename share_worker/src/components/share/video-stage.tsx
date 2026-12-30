import type { CSSProperties, ReactNode } from "react";
import { Video } from "@/kobra/ui/video";
import { usePlayer } from "@/lib/player";
import { useShare } from "@/lib/use-share";
import { cn } from "@/lib/utils";

const FALLBACK_RATIO = 16 / 9;

export function StageColumn({
  hasTimeline,
  children,
}: {
  hasTimeline: boolean;
  children: ReactNode;
}) {
  const { item } = useShare();
  const ratio =
    item.width && item.height ? item.width / item.height : FALLBACK_RATIO;
  return (
    <div
      className="mx-auto grid w-full max-w-(--stage-width) gap-4"
      style={
        {
          "--media-ratio": ratio,
          "--media-width": `calc((100cqh - ${hasTimeline ? "12.5rem" : "6.5rem"}) * ${ratio})`,
          "--stage-width": "max(var(--media-width), 36rem)",
        } as CSSProperties
      }
    >
      {children}
    </div>
  );
}

export function VideoStage({
  fill = false,
  markers,
}: {
  fill?: boolean;
  markers?: ReactNode;
}) {
  const { item, settings, measure } = useShare();
  const player = usePlayer();
  return (
    <Video
      className={cn(
        fill
          ? "size-full rounded-none"
          : "mx-auto aspect-(--media-ratio) w-full max-w-(--media-width) shadow-[0_12px_40px_-12px_rgb(0_0_0/0.25)] dark:shadow-[0_0_0_1px_rgb(255_255_255/0.1)]",
      )}
      title={fill ? item.title : undefined}
      markers={markers}
      src={`/api/media/${item.id}`}
      poster={item.hasPoster ? `/api/poster/${item.id}` : undefined}
      defaultSpeed={settings.speed}
      defaultDuration={item.duration ?? undefined}
      onElement={player.attach}
      onLoadedMetadata={(event) => measure(event.currentTarget)}
      chapters={item.chapters}
      captions={
        item.transcript
          ? [
              {
                src: `/api/captions/${item.id}`,
                srcLang: "en",
                label: "Captions",
              },
            ]
          : []
      }
      storyboard={
        item.storyboard
          ? { ...item.storyboard, url: `/api/storyboard/${item.id}` }
          : undefined
      }
    />
  );
}
