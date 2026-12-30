import { ClockIcon, CodeXmlIcon, LinkIcon } from "lucide-react";
import { useState } from "react";
import { ACCESS_DETAILS } from "./access-label";
import { Button } from "@/kobra/ui/button";
import {
  DropdownMenu,
  DropdownMenuContent,
  DropdownMenuGroup,
  DropdownMenuItem,
  DropdownMenuLabel,
  DropdownMenuSeparator,
  DropdownMenuShortcut,
  DropdownMenuTrigger,
} from "@/kobra/ui/dropdown-menu";
import { toast } from "@/kobra/ui/toast";
import { formatDuration } from "@/lib/format";
import { usePlayer } from "@/lib/player";
import { useCopy } from "@/lib/use-copy";
import { useShare } from "@/lib/use-share";

export function ShareMenu({ onManageAccess }: { onManageAccess: () => void }) {
  const { item, origin, isOwner } = useShare();
  const player = usePlayer();
  const { copy } = useCopy();
  const [moment, setMoment] = useState(0);
  const link = `${origin}/${item.id}`;
  const { label, Icon } = ACCESS_DETAILS[item.access];

  const copyWith = async (text: string, message: string) => {
    if (await copy(text)) toast({ message });
  };
  const embed = () => {
    const ratio =
      item.width && item.height ? `${item.width} / ${item.height}` : "16 / 9";
    return `<iframe src="${origin}/embed/${item.id}" title="${item.title.replaceAll("&", "&amp;").replaceAll('"', "&quot;")}" style="width:100%;aspect-ratio:${ratio};border:0;border-radius:12px" allow="autoplay; fullscreen; picture-in-picture" allowfullscreen></iframe>`;
  };

  return (
    <DropdownMenu
      onOpenChange={(open) => {
        if (open) setMoment(Math.floor(player.time()));
      }}
    >
      <DropdownMenuTrigger render={<Button />}>
        <LinkIcon data-icon="inline-start" />
        Share
      </DropdownMenuTrigger>
      <DropdownMenuContent align="end" className="w-60">
        <DropdownMenuItem onClick={() => void copyWith(link, "Link copied")}>
          <LinkIcon />
          Copy link
        </DropdownMenuItem>
        {item.kind === "video" ? (
          <>
            <DropdownMenuItem
              disabled={moment === 0}
              onClick={() =>
                void copyWith(
                  `${link}?t=${moment}`,
                  `Link to ${formatDuration(moment)} copied`,
                )
              }
            >
              <ClockIcon />
              Copy link at this time
              <DropdownMenuShortcut>
                <span className="font-mono tabular-nums">
                  {formatDuration(moment)}
                </span>
              </DropdownMenuShortcut>
            </DropdownMenuItem>
            <DropdownMenuItem
              onClick={() => void copyWith(embed(), "Embed code copied")}
            >
              <CodeXmlIcon />
              Copy embed code
            </DropdownMenuItem>
          </>
        ) : null}
        <DropdownMenuSeparator />
        {isOwner ? (
          <DropdownMenuItem onClick={onManageAccess}>
            <Icon />
            {label}
            <DropdownMenuShortcut>Change</DropdownMenuShortcut>
          </DropdownMenuItem>
        ) : (
          <DropdownMenuGroup>
            <DropdownMenuLabel>
              <span className="flex items-center gap-2">
                <Icon className="size-4" />
                {label}
              </span>
            </DropdownMenuLabel>
          </DropdownMenuGroup>
        )}
      </DropdownMenuContent>
    </DropdownMenu>
  );
}
