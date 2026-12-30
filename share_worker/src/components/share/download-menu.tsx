import {
  ArchiveIcon,
  AudioLinesIcon,
  CaptionsIcon,
  DownloadIcon,
  FileTextIcon,
  FilmIcon,
  ImageIcon,
} from "lucide-react";
import { Button } from "@/kobra/ui/button";
import {
  DropdownMenu,
  DropdownMenuContent,
  DropdownMenuItem,
  DropdownMenuSeparator,
  DropdownMenuShortcut,
  DropdownMenuTrigger,
} from "@/kobra/ui/dropdown-menu";
import { formatBytes } from "@/lib/format";
import { useShare } from "@/lib/use-share";

export function DownloadMenu() {
  const { item, settings, isOwner } = useShare();
  if (!settings.downloads && !isOwner) return null;

  const isVideo = item.kind === "video";
  const files = [
    {
      kind: "original",
      label: isVideo ? "Video" : "Image",
      detail: formatBytes(item.size),
      Icon: isVideo ? FilmIcon : ImageIcon,
      shown: true,
    },
    {
      kind: "audio",
      label: "Audio",
      detail: "M4A",
      Icon: AudioLinesIcon,
      shown: item.hasAudio,
    },
    {
      kind: "vtt",
      label: "Captions",
      detail: "VTT",
      Icon: CaptionsIcon,
      shown: item.transcript !== null,
    },
    {
      kind: "srt",
      label: "Subtitles",
      detail: "SRT",
      Icon: CaptionsIcon,
      shown: item.transcript !== null,
    },
    {
      kind: "txt",
      label: "Transcript",
      detail: "TXT",
      Icon: FileTextIcon,
      shown: item.transcript !== null,
    },
  ].filter((file) => file.shown);
  const address = (kind: string) => `/api/download/${item.id}/${kind}`;

  if (files.length === 1) {
    return (
      <Button
        variant="outline"
        nativeButton={false}
        render={<a href={address("original")} download />}
      >
        <DownloadIcon data-icon="inline-start" />
        <span className="max-sm:sr-only">Download</span>
      </Button>
    );
  }
  return (
    <DropdownMenu>
      <DropdownMenuTrigger render={<Button variant="outline" />}>
        <DownloadIcon data-icon="inline-start" />
        <span className="max-sm:sr-only">Download</span>
      </DropdownMenuTrigger>
      <DropdownMenuContent align="end" className="w-56">
        {files.map(({ kind, label, detail, Icon }) => (
          <DropdownMenuItem
            key={kind}
            render={<a href={address(kind)} download />}
          >
            <Icon />
            {label}
            <DropdownMenuShortcut>{detail}</DropdownMenuShortcut>
          </DropdownMenuItem>
        ))}
        <DropdownMenuSeparator />
        <DropdownMenuItem render={<a href={address("zip")} download />}>
          <ArchiveIcon />
          Everything
          <DropdownMenuShortcut>ZIP</DropdownMenuShortcut>
        </DropdownMenuItem>
      </DropdownMenuContent>
    </DropdownMenu>
  );
}
