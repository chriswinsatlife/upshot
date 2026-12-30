import type { ShareResult } from "@/lib/share-types";
import { getParticipant, getShareAccess } from "@/lib/access.server";
import { enabledProviders } from "@/lib/auth.server";
import { parseChapters } from "@/lib/chapters";
import { readStoryboardMeta } from "@/lib/storyboard";
import { getAuthor, getLikeCount, getTranscript } from "@/lib/uploads.server";

export const SHARE_ID = /^[a-z0-9]{8,32}$/;

export async function loadShareResult(
  request: Request,
  id: string,
): Promise<ShareResult | null> {
  if (!SHARE_ID.test(id)) return null;
  const share = await getShareAccess(request, id);
  if (!share) return null;
  const { upload, settings, isOwner, canView } = share;
  if (!canView) {
    return {
      status: upload.access === "password" ? "password" : "private",
      id,
    };
  }

  const isVideo = upload.mediaType === "video";
  const [transcript, likes, participant] = await Promise.all([
    isVideo && settings.transcript ? getTranscript(upload) : null,
    getLikeCount(id),
    getParticipant(request, share),
  ]);
  return {
    status: "open",
    item: {
      id,
      title: upload.title?.trim() || upload.filename.replace(/\.\w+$/, ""),
      kind: isVideo ? "video" : "image",
      contentType: upload.contentType,
      size: upload.size,
      width: upload.width,
      height: upload.height,
      duration: upload.duration,
      createdAt: upload.createdAt,
      views: upload.views,
      summary: settings.summary ? upload.summary : null,
      chapters: settings.chapters
        ? parseChapters(upload.chapters, upload.duration)
        : [],
      storyboard: upload.storyboardKey
        ? readStoryboardMeta(upload.storyboardMeta)
        : null,
      transcript,
      hasPoster: upload.posterKey !== null,
      hasAudio: upload.audioKey !== null,
      access: upload.access,
      hasPassword: upload.passwordHash !== null,
    },
    settings,
    author: getAuthor(),
    origin: new URL(request.url).origin,
    likes,
    isOwner,
    participant,
    providers: enabledProviders(),
  };
}
