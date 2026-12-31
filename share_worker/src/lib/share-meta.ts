import type { ShareResult } from "@/lib/share-types";
import { formatDuration } from "@/lib/format";

export function shareMeta(share: ShareResult | undefined) {
  if (!share) return [{ title: "Upshot" }];
  if (share.status !== "open" || share.item.access !== "link") {
    return [
      { title: share.status === "password" ? "Password needed" : "Private" },
      { property: "og:site_name", content: "Upshot" },
      { name: "robots", content: "noindex, noarchive" },
    ];
  }

  const { item, author, origin } = share;
  const isVideo = item.kind === "video";
  const description =
    item.summary?.split("\n")[0] ??
    [
      author ? `Shared by ${author.name}` : null,
      item.duration ? formatDuration(item.duration) : null,
      item.width && item.height ? `${item.width} × ${item.height}` : null,
    ]
      .filter(Boolean)
      .join(" · ");
  const image = isVideo
    ? item.hasPoster
      ? `${origin}/api/poster/${item.id}`
      : null
    : `${origin}/api/image/${item.id}`;
  const size =
    item.width && item.height
      ? [
          { property: "og:video:width", content: String(item.width) },
          { property: "og:video:height", content: String(item.height) },
        ]
      : [];

  return [
    { title: item.title },
    { name: "description", content: description },
    { property: "og:site_name", content: "Upshot" },
    { property: "og:title", content: item.title },
    { property: "og:description", content: description },
    { property: "og:type", content: isVideo ? "video.other" : "website" },
    ...(isVideo
      ? [
          {
            property: "og:video",
            content: `${origin}/api/media/${item.id}`,
          },
          { property: "og:video:type", content: item.contentType },
          ...size,
        ]
      : []),
    ...(image
      ? [
          { property: "og:image", content: image },
          { name: "twitter:card", content: "summary_large_image" },
          { name: "twitter:title", content: item.title },
          { name: "twitter:description", content: description },
          { name: "twitter:image", content: image },
        ]
      : []),
  ];
}
