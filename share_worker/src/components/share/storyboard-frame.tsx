import type { StoryboardMeta } from "@/lib/storyboard";
import { cn } from "@/lib/utils";

export function StoryboardFrame({
  shareId,
  meta,
  time,
  width,
  className,
}: {
  shareId: string;
  meta: StoryboardMeta;
  time: number;
  width: number;
  className?: string;
}) {
  const index = Math.max(
    0,
    Math.min(meta.count - 1, Math.floor(time / meta.interval)),
  );
  const scale = width / meta.tileWidth;
  const height = meta.tileHeight * scale;
  const rows = Math.ceil(meta.count / meta.columns);
  return (
    <span
      aria-hidden
      className={cn("block shrink-0 bg-no-repeat", className)}
      style={{
        width,
        height,
        backgroundImage: `url(/api/storyboard/${shareId})`,
        backgroundSize: `${meta.columns * width}px ${rows * height}px`,
        backgroundPosition: `-${(index % meta.columns) * width}px -${Math.floor(index / meta.columns) * height}px`,
      }}
    />
  );
}
