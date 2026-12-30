import { ChevronLeftIcon } from "lucide-react";
import { useCallback, useEffect, useRef, useState } from "react";
import { ImageActions, ImageStage } from "./image-stage";
import { Rail, useViewerTabs } from "./rail";
import { ReactionBar } from "./reaction-bar";
import { ShareHeader } from "./share-header";
import { TimelineMarkers, useHasMarkers } from "./timeline-markers";
import { TimelineStrip } from "./timeline-strip";
import { StageColumn, VideoStage } from "./video-stage";
import type { RailMode } from "./rail";
import type { OpenShare } from "@/lib/share-types";
import { Button } from "@/kobra/ui/button";
import { Tabs, TabsList, TabsTrigger } from "@/kobra/ui/tabs";
import { Toasts } from "@/kobra/ui/toast";
import { PlayerProvider } from "@/lib/player";
import { ShareProvider, useShare } from "@/lib/use-share";
import { useStartingTime } from "@/lib/use-starting-time";
import { useViewTracking } from "@/lib/use-view-tracking";
import { cn } from "@/lib/utils";

type StageView = "player" | "timeline";

const TYPING = "input, textarea, select, [contenteditable]";

function useCommentShortcut(enabled: boolean, start: () => void) {
  useEffect(() => {
    if (!enabled) return;
    const onKeyDown = (event: KeyboardEvent) => {
      const { key, metaKey, ctrlKey, altKey, shiftKey, target } = event;
      if (key !== "c" || metaKey || ctrlKey || altKey || shiftKey) return;
      if (target instanceof Element && target.closest(TYPING)) return;
      event.preventDefault();
      start();
    };
    window.addEventListener("keydown", onKeyDown);
    return () => window.removeEventListener("keydown", onKeyDown);
  }, [enabled, start]);
}

function RecordingStage({
  onOpenComment,
  onStartComment,
}: {
  onOpenComment: (commentId: string) => void;
  onStartComment: () => void;
}) {
  const { item } = useShare();
  const hasMarkers = useHasMarkers();
  const [view, setView] = useState<StageView>("player");
  const hasTimeline = item.storyboard !== null;

  return (
    <StageColumn showsTimeline={view === "timeline"}>
      <VideoStage
        markers={
          view === "player" && hasMarkers ? (
            <TimelineMarkers onOpenComment={onOpenComment} />
          ) : undefined
        }
      />
      {view === "timeline" ? (
        <TimelineStrip onOpenComment={onOpenComment} />
      ) : null}
      <div className="grid items-center gap-3 sm:grid-cols-[1fr_auto_1fr]">
        {hasTimeline ? (
          <Tabs
            value={view}
            onValueChange={(next) => setView(next as StageView)}
          >
            <TabsList>
              <TabsTrigger value="player">Player</TabsTrigger>
              <TabsTrigger value="timeline">Timeline</TabsTrigger>
            </TabsList>
          </Tabs>
        ) : null}
        <div className="flex justify-center sm:col-start-2">
          <ReactionBar onComment={onStartComment} />
        </div>
      </div>
    </StageColumn>
  );
}

function SharePageContent() {
  const { item, isOwner, canComment } = useShare();
  const [mode, setMode] = useState<RailMode>("viewer");
  const [hidden, setHidden] = useState(false);
  const [tab, setTab] = useState("comments");
  const [highlightedId, setHighlightedId] = useState<string | null>(null);
  const composer = useRef<HTMLTextAreaElement>(null);
  const viewerTabs = useViewerTabs();
  const hasRail = mode === "manage" || viewerTabs.length > 0;
  const shown = hasRail && !hidden;

  useStartingTime();
  useViewTracking(item.id, item.duration, !isOwner);

  const openComments = useCallback(() => {
    setMode("viewer");
    setHidden(false);
    setTab("comments");
  }, []);
  const startComment = useCallback(() => {
    openComments();
    requestAnimationFrame(() =>
      requestAnimationFrame(() => composer.current?.focus()),
    );
  }, [openComments]);
  useCommentShortcut(canComment, startComment);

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
      />
      <div className="flex min-h-0 flex-1 flex-col lg:flex-row">
        <main className="flex min-w-0 flex-1 flex-col bg-(--shell-canvas) lg:[container-type:size] lg:overflow-y-auto">
          <div className="grid gap-3 p-3 lg:my-auto">
            {item.kind === "video" ? (
              <RecordingStage
                onStartComment={startComment}
                onOpenComment={(id) => {
                  openComments();
                  setHighlightedId(id);
                }}
              />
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
              "relative shrink-0 overflow-hidden border-t bg-background max-lg:h-[34rem] lg:border-s lg:border-t-0 lg:transition-[width] lg:duration-300 lg:ease-[cubic-bezier(0.32,0.72,0,1)] motion-reduce:transition-none",
              shown ? "lg:w-96" : "lg:w-12",
            )}
          >
            {shown ? null : (
              <Button
                variant="ghost"
                size="icon"
                aria-label="Show sidebar"
                className="absolute end-2 top-2 max-lg:hidden"
                onClick={() => setHidden(false)}
              >
                <ChevronLeftIcon />
              </Button>
            )}
            <div
              inert={!shown}
              className={cn(
                "h-full transition-opacity duration-150 lg:w-96",
                !shown && "lg:opacity-0",
              )}
            >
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
