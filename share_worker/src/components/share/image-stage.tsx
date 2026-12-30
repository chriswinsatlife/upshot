import { CopyIcon, HeartIcon } from "lucide-react";
import { useEffect, useState } from "react";
import { Button } from "@/kobra/ui/button";
import { toast } from "@/kobra/ui/toast";
import { send } from "@/lib/send";
import { useShare } from "@/lib/use-share";
import { cn } from "@/lib/utils";

interface Likes {
  count: number;
  liked: boolean;
}

export function ImageStage() {
  const { item } = useShare();
  return (
    <div className="flex min-h-0 w-full items-center justify-center">
      <img
        src={`/api/image/${item.id}`}
        alt={item.title}
        width={item.width ?? undefined}
        height={item.height ?? undefined}
        className="h-auto max-h-[calc(100cqh-4.25rem)] w-auto max-w-full rounded-xl bg-background shadow-lg ring-1 ring-foreground/10"
      />
    </div>
  );
}

export function ImageActions() {
  const { item, likes: initial, settings, needsSignIn } = useShare();
  const [likes, setLikes] = useState<Likes>({ count: initial, liked: false });
  const address = `/api/likes/${item.id}`;

  useEffect(() => {
    if (!settings.reactions) return;
    void send<Likes>(address, "GET").then((result) => {
      if (result.ok) setLikes(result.data);
    });
  }, [address, settings.reactions]);

  const toggleLike = async () => {
    const result = await send<Likes>(address, likes.liked ? "DELETE" : "POST");
    if (result.ok) setLikes(result.data);
    else toast({ message: result.error, state: "error" });
  };
  const copyImage = async () => {
    try {
      const response = await fetch(`/api/image/${item.id}`);
      const bitmap = await createImageBitmap(await response.blob());
      const canvas = new OffscreenCanvas(bitmap.width, bitmap.height);
      canvas.getContext("2d")?.drawImage(bitmap, 0, 0);
      const png = await canvas.convertToBlob({ type: "image/png" });
      await navigator.clipboard.write([
        new ClipboardItem({ "image/png": png }),
      ]);
      toast({ message: "Image copied" });
    } catch {
      toast({ message: "Copying was blocked by the browser", state: "error" });
    }
  };

  return (
    <div className="flex items-center justify-center gap-2">
      {settings.reactions ? (
        <Button
          variant="outline"
          rounded
          aria-pressed={likes.liked}
          disabled={needsSignIn}
          onClick={() => void toggleLike()}
        >
          <HeartIcon
            data-icon="inline-start"
            className={cn(likes.liked && "fill-current")}
          />
          <span className="tabular-nums">{likes.count}</span>
          <span className="sr-only">Likes</span>
        </Button>
      ) : null}
      <Button variant="outline" rounded onClick={() => void copyImage()}>
        <CopyIcon data-icon="inline-start" />
        Copy image
      </Button>
    </div>
  );
}
