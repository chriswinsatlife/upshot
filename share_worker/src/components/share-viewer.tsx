import { SkeletonLine, useKumoToastManager } from "@cloudflare/kumo";
import { Button, LinkButton } from "@cloudflare/kumo/components/button";
import { CopyIcon, DownloadSimpleIcon } from "@phosphor-icons/react";
import { useCallback, useEffect, useRef, useState } from "react";
import type { Upload } from "@/db/schema";
import type { Author } from "@/lib/uploads.server";
import type { AuthState } from "@/lib/use-auth";
import { CommentsPanel } from "@/components/comments-panel";
import { LikeButton } from "@/components/like-button";
import { ShareHeader } from "@/components/share-header";
import { SharePageLayout } from "@/components/share-page-layout";
import { formatTimeAgo, formatViews } from "@/lib/format";
import { useAuth } from "@/lib/use-auth";
import { useShareActivity } from "@/lib/use-share-activity";
import { recordShareView } from "@/lib/viewer-identity";

interface ShareViewerProps {
  upload: Upload;
  author: Author | null;
  origin: string;
  likeCount: number;
  auth: AuthState;
}

export function ShareViewer({
  upload,
  author,
  origin,
  likeCount,
  auth: initialAuth,
}: ShareViewerProps) {
  const mediaSource = `${origin}/api/image/${upload.id}`;
  const [loadedImageSource, setLoadedImageSource] = useState<string | null>(
    null,
  );
  const [views, setViews] = useState(upload.views);
  const [aspectRatio, setAspectRatio] = useState(
    upload.width && upload.height ? upload.width / upload.height : 16 / 9,
  );
  const imageRef = useRef<HTMLImageElement | null>(null);
  const toastManager = useKumoToastManager();
  const { auth, signOut } = useAuth(initialAuth);
  const imageLoaded = loadedImageSource === mediaSource;
  // Comments/likes need both the upload's own switch and a deployment
  // that actually has sign-in configured.
  const showComments = upload.socialEnabled && auth.authEnabled;

  const activity = useShareActivity(upload.id, {
    enabled: showComments,
    withReactions: false,
  });

  // Count each viewer once, client-guarded — good enough without auth.
  useEffect(() => {
    void recordShareView(upload.id).then(
      (counted) => counted && setViews((count) => count + 1),
    );
  }, [upload.id]);

  const showLoadedImage = useCallback(
    (image: HTMLImageElement) => {
      if (image.naturalWidth > 0 && image.naturalHeight > 0) {
        setAspectRatio(image.naturalWidth / image.naturalHeight);
      }
      setLoadedImageSource(mediaSource);
    },
    [mediaSource],
  );

  useEffect(() => {
    if (imageRef.current?.complete) showLoadedImage(imageRef.current);
  }, [showLoadedImage]);

  const handleCopyImage = async () => {
    try {
      const response = await fetch(mediaSource);
      const blob = await response.blob();
      await navigator.clipboard.write([
        new ClipboardItem({ [blob.type]: blob }),
      ]);
      toastManager.add({ title: "Image copied" });
    } catch {
      toastManager.add({ title: "Failed to copy image", variant: "error" });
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
                icon={<CopyIcon weight="bold" />}
                onClick={() => void handleCopyImage()}
              >
                Copy Image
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
        <>
          {!imageLoaded && (
            <SkeletonLine
              minWidth={100}
              maxWidth={100}
              minDuration={1.5}
              maxDuration={1.5}
              minDelay={0}
              maxDelay={0}
              className="h-full w-full"
            />
          )}
          <img
            ref={imageRef}
            src={mediaSource}
            alt={upload.filename}
            className={`h-full w-full object-contain ${imageLoaded ? "block" : "hidden"}`}
            onLoad={(event) => showLoadedImage(event.currentTarget)}
            onError={() => setLoadedImageSource(mediaSource)}
          />
        </>
      }
      sidebar={
        showComments && (
          <CommentsPanel activity={activity} auth={auth} className="h-full" />
        )
      }
    />
  );
}
