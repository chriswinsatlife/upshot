import { SlidersHorizontalIcon } from "lucide-react";
import { ACCESS_DETAILS } from "./access-label";
import { AccountMenu } from "./account-menu";
import { DownloadMenu } from "./download-menu";
import { EditableTitle } from "./editable-title";
import { ShareMenu } from "./share-menu";
import { ThemeButton } from "./theme-button";
import type { ManageTab, RailMode } from "./rail";
import { Button } from "@/kobra/ui/button";
import { formatTimeAgo, formatViews } from "@/lib/format";
import { useShare } from "@/lib/use-share";

export function ShareHeader({
  mode,
  onManage,
  onLeaveManage,
}: {
  mode: RailMode;
  onManage: (tab: ManageTab) => void;
  onLeaveManage: () => void;
}) {
  const { item, author, isOwner } = useShare();
  const { label, Icon } = ACCESS_DETAILS[item.access];
  const details = [author?.name, formatTimeAgo(item.createdAt)].filter(Boolean);
  const views = formatViews(item.views);

  return (
    <header className="grid shrink-0 grid-cols-[minmax(0,1fr)_auto] items-center gap-x-3 gap-y-2 border-b bg-background px-4 py-3 sm:grid-cols-[minmax(0,1fr)_auto_auto] sm:gap-y-0.5">
      <EditableTitle />
      <div className="flex items-center gap-2 max-sm:col-start-2 max-sm:row-start-2 sm:row-span-2">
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
      </div>
      <div className="flex items-center gap-1 max-sm:col-start-2 max-sm:row-start-1 max-sm:justify-self-end sm:row-span-2">
        <ThemeButton />
        <AccountMenu />
      </div>
      <p
        suppressHydrationWarning
        className="truncate text-[0.8125rem] leading-4 text-muted-foreground tabular-nums max-sm:col-start-1 max-sm:row-start-2"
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
    </header>
  );
}
