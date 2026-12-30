import { useRef, useState } from "react";
import { ImageActions, ImageStage } from "./image-stage";
import { Rail, useViewerTabs } from "./rail";
import { ReactionBar } from "./reaction-bar";
import { ShareHeader } from "./share-header";
import { TimelineStrip } from "./timeline-strip";
import { StageColumn, VideoStage } from "./video-stage";
import type { RailMode } from "./rail";
import type { OpenShare } from "@/lib/share-types";
import { Toasts } from "@/kobra/ui/toast";
import { PlayerProvider } from "@/lib/player";
import { ShareProvider, useShare } from "@/lib/use-share";
import { useStartingTime } from "@/lib/use-starting-time";
import { useViewTracking } from "@/lib/use-view-tracking";
import { cn } from "@/lib/utils";

function SharePageContent() {
  const { item, isOwner } = useShare();
  const [mode, setMode] = useState<RailMode>("viewer");
  const [hidden, setHidden] = useState(false);
  const [tab, setTab] = useState(item.summary ? "summary" : "comments");
  const [highlightedId, setHighlightedId] = useState<string | null>(null);
  const composer = useRef<HTMLTextAreaElement>(null);
  const viewerTabs = useViewerTabs();
  const isVideo = item.kind === "video";
  const hasRail = mode === "manage" || viewerTabs.length > 0;
  const shown = hasRail && !hidden;

  useStartingTime();
  useViewTracking(item.id, item.duration, !isOwner);

  const openComments = () => {
    setMode("viewer");
    setHidden(false);
    setTab("comments");
  };
  const startComment = () => {
    openComments();
    requestAnimationFrame(() =>
      requestAnimationFrame(() => composer.current?.focus()),
    );
  };

  return (
    <div className="flex min-h-svh flex-col lg:h-svh lg:overflow-hidden">
      <ShareHeader
        mode={mode}
        onManage={(next) => {
          setMode("manage");
          setTab(next);
          setHidden(false);
        }}
        onLeaveManage={() => setMode("viewer")}
        onShowSidebar={hasRail && hidden ? () => setHidden(false) : null}
      />
      <div className="flex min-h-0 flex-1 flex-col lg:flex-row">
        <main className="flex min-w-0 flex-1 flex-col bg-(--shell-canvas) lg:[container-type:size] lg:overflow-y-auto">
          <div className="my-auto grid gap-3 p-3">
            {isVideo ? (
              <StageColumn>
                <VideoStage />
                <TimelineStrip
                  onOpenComment={(id) => {
                    openComments();
                    setHighlightedId(id);
                  }}
                />
                <ReactionBar onComment={startComment} />
              </StageColumn>
            ) : (
              <>
                <ImageStage />
                <ImageActions />
              </>
            )}
          </div>
        </main>
        {hasRail ? (
          <aside
            className={cn(
              "shrink-0 overflow-hidden border-t bg-background max-lg:h-[34rem] lg:border-t-0 lg:transition-[width] lg:duration-300 lg:ease-[cubic-bezier(0.32,0.72,0,1)] motion-reduce:transition-none",
              shown ? "lg:w-96 lg:border-s" : "lg:w-0",
            )}
            inert={!shown}
          >
            <div className="h-full lg:w-96">
              <Rail
                mode={mode}
                tab={tab}
                onTabChange={setTab}
                onHide={() => setHidden(true)}
                onLeaveManage={() => setMode("viewer")}
                highlightedId={highlightedId}
                composerRef={composer}
              />
            </div>
          </aside>
        ) : null}
      </div>
      <Toasts />
    </div>
  );
}

export function SharePage({ share }: { share: OpenShare }) {
  return (
    <ShareProvider share={share}>
      <PlayerProvider>
        <SharePageContent />
      </PlayerProvider>
    </ShareProvider>
  );
}
