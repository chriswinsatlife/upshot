import { VideoStage } from "./video-stage";
import type { OpenShare } from "@/lib/share-types";
import { PlayerProvider } from "@/lib/player";
import { ShareProvider, useShare } from "@/lib/use-share";
import { useStartingTime } from "@/lib/use-starting-time";
import { useViewTracking } from "@/lib/use-view-tracking";

function EmbeddedItem() {
  const { item, isOwner, participant } = useShare();
  useStartingTime();
  useViewTracking(item.id, item.duration, !isOwner, participant?.sub ?? null);
  return (
    <main className="flex h-svh items-center justify-center overflow-hidden bg-black">
      {item.kind === "video" ? (
        <VideoStage fill />
      ) : (
        <img
          src={`/api/image/${item.id}`}
          alt={item.title}
          className="max-h-full max-w-full object-contain"
        />
      )}
    </main>
  );
}

export function EmbedPage({ share }: { share: OpenShare }) {
  return (
    <ShareProvider share={share}>
      <PlayerProvider>
        <EmbeddedItem />
      </PlayerProvider>
    </ShareProvider>
  );
}
