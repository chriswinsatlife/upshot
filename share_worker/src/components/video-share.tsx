import { Tabs, useKumoToastManager } from "@cloudflare/kumo";
import { Button, LinkButton } from "@cloudflare/kumo/components/button";
import { DownloadSimpleIcon, LinkIcon } from "@phosphor-icons/react";
import { useCallback, useEffect, useMemo, useRef, useState } from "react";
import type { Upload } from "@/db/schema";
import type { Author } from "@/lib/uploads.server";
import type { Transcript } from "@/lib/transcript";
import type { Chapter } from "@/components/video-player";
import type { AuthState } from "@/lib/use-auth";
import { CommentsPanel } from "@/components/comments-panel";
import { LikeButton } from "@/components/like-button";
import { ShareHeader } from "@/components/share-header";
import { SharePageLayout } from "@/components/share-page-layout";
import { TranscriptPanel } from "@/components/transcript-panel";
import { VideoPlayer, getChapterAtTime } from "@/components/video-player";
import { formatDuration, formatTimeAgo, formatViews } from "@/lib/format";
import { parseStoryboardMeta } from "@/lib/storyboard";
import { useAuth } from "@/lib/use-auth";
import { recordShareView } from "@/lib/viewer-identity";

interface VideoShareProps {
  upload: Upload;
  author: Author | null;
  origin: string;
  transcript: Transcript | null;
  likeCount: number;
  auth: AuthState;
}

export function VideoShare({
  upload,
  author,
  origin,
  transcript,
  likeCount,
  auth: initialAuth,
}: VideoShareProps) {
  const [currentTime, setCurrentTime] = useState(0);
  const [activeTab, setActiveTab] = useState(
    transcript ? "transcript" : "comments",
  );
  const [views, setViews] = useState(upload.views);
  const [aspectRatio, setAspectRatio] = useState(
    upload.width && upload.height ? upload.width / upload.height : 16 / 9,
  );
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
  const hasTranscript = transcript !== null;
  // Comments/likes need both the upload's own switch and a deployment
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

  const chapters = useMemo<Array<Chapter> | undefined>(() => {
    if (!upload.chapters) return undefined;
    try {
      const parsed: Array<{ title: string; start: number }> = JSON.parse(
        upload.chapters,
      );
      if (!Array.isArray(parsed) || parsed.length === 0) return undefined;
      return parsed.map((chapter, index) => ({
        title: chapter.title,
        startTime: chapter.start,
        endTime:
          index < parsed.length - 1
            ? parsed[index + 1].start
            : (upload.duration ?? Number.MAX_SAFE_INTEGER),
      }));
    } catch {
      return undefined;
    }
  }, [upload.chapters, upload.duration]);

  const currentChapter = useMemo(() => {
    if (!chapters?.length) return null;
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

  // Tabs only make sense once there's something to switch between.
  const showSidebarTabs = hasTranscript && showComments;
  const sidebarTabs = (
    <div className="shrink-0 pb-2">
      <Tabs
        tabs={[
          { value: "transcript", label: "Transcript" },
          { value: "comments", label: "Comments" },
        ]}
        value={activeTab}
        onValueChange={setActiveTab}
        className="max-w-max"
      />
    </div>
  );

  const sidebarContent =
    activeTab === "transcript" && hasTranscript ? (
      <TranscriptPanel
        transcript={transcript}
        currentTime={currentTime}
        onSeek={handleSeek}
        storyboard={storyboard}
        className="h-full"
      />
    ) : showComments ? (
      <CommentsPanel
        uploadId={upload.id}
        currentTime={currentTime}
        onSeek={handleSeek}
        auth={auth}
        className="h-full"
      />
    ) : null;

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
              {showComments && (
                <LikeButton
                  uploadId={upload.id}
                  auth={auth}
                  initialCount={likeCount}
                />
              )}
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
        <VideoPlayer
          src={mediaSource}
          poster={posterSource}
          initialTime={currentTime}
          subtitlesUrl={subtitlesUrl}
          thumbnailsUrl={thumbnailsUrl}
          onActivate={handlePlayerActivate}
          onTimeUpdate={handlePlayerTimeUpdate}
        />
      }
      belowMedia={
        currentChapter && (
          <div className="px-4 lg:px-0">
            <CurrentChapterIndicator chapter={currentChapter} />
          </div>
        )
      }
      sidebar={
        sidebarContent && (
          <>
            {showSidebarTabs && sidebarTabs}
            <div className="min-h-0 flex-1">{sidebarContent}</div>
          </>
        )
      }
    />
  );
}

function CurrentChapterIndicator({ chapter }: { chapter: Chapter }) {
  return (
    <div className="mt-3 flex items-center gap-2">
      <span className="inline-flex items-center gap-1.5 rounded-md border border-neutral-200 bg-white px-2.5 py-1 text-xs font-medium text-neutral-700">
        <span className="size-1.5 animate-pulse rounded-full bg-neutral-900" />
        {chapter.title}
      </span>
      <span className="font-mono text-xs text-neutral-400 tabular-nums">
        {formatDuration(chapter.startTime)}
      </span>
    </div>
  );
}
