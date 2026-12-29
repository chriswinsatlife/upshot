import { Tabs, useKumoToastManager } from "@cloudflare/kumo";
import { Button, LinkButton } from "@cloudflare/kumo/components/button";
import { DownloadSimpleIcon, LinkIcon } from "@phosphor-icons/react";
import { useCallback, useEffect, useMemo, useRef, useState } from "react";
import type { ReactNode } from "react";
import type { Upload } from "@/db/schema";
import type { Author } from "@/lib/uploads.server";
import type { Transcript } from "@/lib/transcript";
import type { Chapter } from "@/components/video-player";
import type { AuthState } from "@/lib/use-auth";
import { CommentsPanel } from "@/components/comments-panel";
import { ReactionBar } from "@/components/reaction-bar";
import { ShareHeader } from "@/components/share-header";
import { SharePageLayout } from "@/components/share-page-layout";
import { SummaryPanel } from "@/components/summary-panel";
import { TimelineMarkers } from "@/components/timeline-markers";
import { TranscriptPanel } from "@/components/transcript-panel";
import { VideoPlayer, getChapterAtTime } from "@/components/video-player";
import { formatTimeAgo, formatViews } from "@/lib/format";
import { parseStoryboardMeta } from "@/lib/storyboard";
import { useAuth } from "@/lib/use-auth";
import { useShareActivity } from "@/lib/use-share-activity";
import { recordShareView } from "@/lib/viewer-identity";

type ShareTab = "summary" | "transcript" | "comments";

const TAB_LABELS: Record<ShareTab, string> = {
  summary: "Summary",
  transcript: "Transcript",
  comments: "Comments",
};

interface VideoShareProps {
  upload: Upload;
  author: Author | null;
  origin: string;
  transcript: Transcript | null;
  auth: AuthState;
}

export function VideoShare({
  upload,
  author,
  origin,
  transcript,
  auth: initialAuth,
}: VideoShareProps) {
  const [currentTime, setCurrentTime] = useState(0);
  const [commentRequests, setCommentRequests] = useState(0);
  const [views, setViews] = useState(upload.views);
  const [aspectRatio, setAspectRatio] = useState(
    upload.width && upload.height ? upload.width / upload.height : 16 / 9,
  );
  const playerRef = useRef<HTMLDivElement>(null);
  const activeVideoRef = useRef<HTMLVideoElement | null>(null);
  const toastManager = useKumoToastManager();
  const { auth, signOut } = useAuth(initialAuth);

  const mediaSource = `${origin}/api/media/${upload.id}`;
  const posterSource = upload.posterKey
    ? `${origin}/api/poster/${upload.id}`
    : undefined;
  const subtitlesUrl = upload.transcriptKey
    ? `${origin}/api/captions/${upload.id}`
    : undefined;
  const thumbnailsUrl = upload.storyboardKey
    ? `${origin}/api/storyboard-vtt/${upload.id}`
    : undefined;
  // Comments and reactions need both the upload's own switch and a deployment
  // that actually has sign-in configured.
  const showComments = upload.socialEnabled && auth.authEnabled;

  // Sprite sheet + grid for the transcript's hover frame previews.
  const storyboard = useMemo(() => {
    if (!upload.storyboardKey || !upload.storyboardMeta) return null;
    try {
      const meta = parseStoryboardMeta(JSON.parse(upload.storyboardMeta));
      return meta
        ? { url: `${origin}/api/storyboard/${upload.id}`, meta }
        : null;
    } catch {
      return null;
    }
  }, [upload.storyboardKey, upload.storyboardMeta, upload.id, origin]);

  const chapters = useMemo<Array<Chapter>>(() => {
    if (!upload.chapters) return [];
    try {
      const parsed: Array<{ title: string; start: number }> = JSON.parse(
        upload.chapters,
      );
      if (!Array.isArray(parsed)) return [];
      parsed.sort((a, b) => a.start - b.start);
      return parsed.map((chapter, index) => ({
        title: chapter.title,
        startTime: chapter.start,
        endTime:
          index < parsed.length - 1
            ? parsed[index + 1].start
            : (upload.duration ?? Number.MAX_SAFE_INTEGER),
      }));
    } catch {
      return [];
    }
  }, [upload.chapters, upload.duration]);

  const tabs: Array<ShareTab> = [
    ...(upload.summary || chapters.length > 0 ? ["summary" as const] : []),
    ...(transcript ? ["transcript" as const] : []),
    ...(showComments ? ["comments" as const] : []),
  ];
  const [activeTab, setActiveTab] = useState<ShareTab>(tabs[0] ?? "summary");

  const currentChapter = useMemo(() => {
    if (chapters.length === 0) return null;
    return getChapterAtTime(chapters, currentTime);
  }, [chapters, currentTime]);

  const handlePlayerActivate = useCallback((element: HTMLVideoElement) => {
    activeVideoRef.current = element;
    if (element.videoWidth > 0 && element.videoHeight > 0) {
      setAspectRatio(element.videoWidth / element.videoHeight);
    }
  }, []);

  const handlePlayerTimeUpdate = useCallback(
    (time: number, element: HTMLVideoElement) => {
      activeVideoRef.current = element;
      setCurrentTime(time);
    },
    [],
  );

  const handleSeek = useCallback((time: number) => {
    const el = activeVideoRef.current;

    if (el) {
      el.currentTime = time;
      void el.play().catch(() => {});
    }

    setCurrentTime(time);
  }, []);

  // Count each viewer once, client-guarded — good enough without auth.
  useEffect(() => {
    void recordShareView(upload.id).then(
      (counted) => counted && setViews((count) => count + 1),
    );
  }, [upload.id]);

  const activity = useShareActivity(upload.id, {
    enabled: showComments,
    withReactions: true,
  });

  const handleReact = async (emoji: string) => {
    if (!(await activity.addReaction(emoji, currentTime))) {
      toastManager.add({ title: "Reaction not saved", variant: "error" });
    }
  };

  const handleComment = () => {
    activeVideoRef.current?.pause();
    setActiveTab("comments");
    setCommentRequests((count) => count + 1);
  };

  const tabContent: Record<ShareTab, ReactNode> = {
    summary: (
      <SummaryPanel
        summary={upload.summary}
        chapters={chapters}
        currentChapter={currentChapter}
        onSeek={handleSeek}
        className="h-full"
      />
    ),
    transcript: transcript && (
      <TranscriptPanel
        transcript={transcript}
        currentTime={currentTime}
        onSeek={handleSeek}
        storyboard={storyboard}
        className="h-full"
      />
    ),
    comments: (
      <CommentsPanel
        activity={activity}
        currentTime={currentTime}
        onSeek={handleSeek}
        auth={auth}
        focusRequest={commentRequests}
        className="h-full"
      />
    ),
  };

  const handleCopyLink = async () => {
    try {
      await navigator.clipboard.writeText(window.location.href);
      toastManager.add({ title: "Link copied" });
    } catch {
      toastManager.add({ title: "Failed to copy link", variant: "error" });
    }
  };

  return (
    <SharePageLayout
      header={
        <ShareHeader
          title={upload.title?.trim() || upload.filename}
          author={author}
          details={[formatTimeAgo(upload.createdAt), formatViews(views)]}
          actions={
            <>
              <Button
                variant="secondary"
                icon={<LinkIcon weight="bold" />}
                onClick={() => void handleCopyLink()}
              >
                Copy Link
              </Button>
              <LinkButton
                href={mediaSource}
                download={upload.filename}
                variant="secondary"
                icon={<DownloadSimpleIcon weight="bold" />}
              >
                Download
              </LinkButton>
            </>
          }
          user={auth.user}
          onSignOut={() => void signOut()}
        />
      }
      mediaAspectRatio={aspectRatio}
      media={
        <div ref={playerRef} className="h-full">
          <VideoPlayer
            src={mediaSource}
            poster={posterSource}
            initialTime={currentTime}
            subtitlesUrl={subtitlesUrl}
            thumbnailsUrl={thumbnailsUrl}
            onActivate={handlePlayerActivate}
            onTimeUpdate={handlePlayerTimeUpdate}
          />
          <TimelineMarkers
            playerRef={playerRef}
            duration={upload.duration ?? 0}
            chapters={chapters}
            comments={activity.comments}
            reactions={activity.reactions}
            onSeek={handleSeek}
          />
        </div>
      }
      belowMedia={
        showComments && (
          <div className="mt-4 flex justify-center px-4 lg:px-0">
            <ReactionBar
              auth={auth}
              onReact={(emoji) => void handleReact(emoji)}
              onComment={handleComment}
            />
          </div>
        )
      }
      sidebar={
        tabs.length > 0 && (
          <>
            {/* Tabs only make sense once there's something to switch between. */}
            {tabs.length > 1 && (
              <div className="shrink-0 pb-4">
                <Tabs
                  tabs={tabs.map((tab) => ({
                    value: tab,
                    label: TAB_LABELS[tab],
                  }))}
                  value={activeTab}
                  onValueChange={(value) => setActiveTab(value as ShareTab)}
                  className="max-w-max"
                />
              </div>
            )}
            <div className="min-h-0 flex-1">{tabContent[activeTab]}</div>
          </>
        )
      }
    />
  );
}
