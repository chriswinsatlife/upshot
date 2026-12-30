import { PanelRightOpenIcon, SlidersHorizontalIcon } from "lucide-react";
import { ACCESS_DETAILS } from "./access-label";
import { AccountMenu } from "./account-menu";
import { DownloadMenu } from "./download-menu";
import { EditableTitle } from "./editable-title";
import { PersonAvatar } from "./person-avatar";
import { ShareMenu } from "./share-menu";
import type { ManageTab, RailMode } from "./rail";
import { useShare } from "@/lib/use-share";
import { formatTimeAgo, formatViews } from "@/lib/format";
import { Button } from "@/kobra/ui/button";

export function ShareHeader({
  mode,
  onManage,
  onLeaveManage,
  onShowSidebar,
}: {
  mode: RailMode;
  onManage: (tab: ManageTab) => void;
  onLeaveManage: () => void;
  onShowSidebar: (() => void) | null;
}) {
  const { item, author, isOwner } = useShare();
  const { label, Icon } = ACCESS_DETAILS[item.access];
  const details = [author?.name, formatTimeAgo(item.createdAt)].filter(Boolean);
  const views = formatViews(item.views);

  return (
    <header className="flex shrink-0 items-center gap-3 border-b bg-background px-4 max-sm:flex-wrap max-sm:py-3 sm:h-16 lg:px-5">
      {author ? <PersonAvatar person={author} size="lg" /> : null}
      <div className="grid min-w-0 flex-1 gap-0.5 max-sm:order-last max-sm:basis-full">
        <EditableTitle />
        <p
          suppressHydrationWarning
          className="truncate text-[0.8125rem] leading-4 text-muted-foreground tabular-nums"
        >
          {details.join(" · ")} ·{" "}
          {isOwner ? (
            <button
              type="button"
              className="rounded-sm underline-offset-4 transition-colors duration-150 outline-none hover:text-foreground hover:underline focus-visible:ring-3 focus-visible:ring-ring/50"
              onClick={() => onManage("insights")}
            >
              {views}
            </button>
          ) : (
            views
          )}
        </p>
      </div>
      <div className="ms-auto flex shrink-0 items-center gap-2">
        {isOwner ? (
          <Button
            variant="ghost"
            aria-pressed={mode === "manage"}
            title={label}
            onClick={() =>
              mode === "manage" ? onLeaveManage() : onManage("access")
            }
          >
            <Icon data-icon="inline-start" className="max-lg:hidden" />
            <span className="max-lg:hidden">{label}</span>
            <SlidersHorizontalIcon className="lg:hidden" aria-label="Manage" />
          </Button>
        ) : null}
        <DownloadMenu />
        <ShareMenu onManageAccess={() => onManage("access")} />
        <AccountMenu onOwnerSignIn={() => onManage("access")} />
        {onShowSidebar ? (
          <Button
            variant="ghost"
            size="icon"
            aria-label="Show sidebar"
            className="max-lg:hidden"
            onClick={onShowSidebar}
          >
            <PanelRightOpenIcon />
          </Button>
        ) : null}
      </div>
    </header>
  );
}
