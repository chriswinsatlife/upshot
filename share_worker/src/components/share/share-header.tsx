import { ACCESS_DETAILS } from "./access-label";
import { DownloadMenu } from "./download-menu";
import { EditableTitle } from "./editable-title";
import { MoreMenu } from "./more-menu";
import { ShareMenu } from "./share-menu";
import type { ManageTab } from "./rail";
import { Button } from "@/kobra/ui/button";
import { useEngagement } from "@/lib/use-engagement";
import { formatTimeAgo, formatViews } from "@/lib/format";
import { useShare } from "@/lib/use-share";

function RecordingAction() {
  const { item, isOwner } = useShare();
  const { action, click } = useEngagement(item.id, !isOwner);
  if (!action) return null;
  return (
    <Button
      nativeButton={false}
      render={<a href={action.url} target="_blank" rel="noopener noreferrer" />}
      onClick={click}
    >
      {action.label}
    </Button>
  );
}

export function ShareHeader({
  onManage,
}: {
  onManage: (tab: ManageTab) => void;
}) {
  const { item, isOwner } = useShare();
  const views = formatViews(item.views);

  return (
    <header className="grid shrink-0 grid-cols-[minmax(0,1fr)_auto] items-center gap-x-3 ps-5 pe-4 pt-4 pb-3">
      <EditableTitle />
      <div className="row-span-2 flex items-center gap-2">
        {item.kind === "video" ? <RecordingAction /> : null}
        <MoreMenu onManage={onManage} />
        <DownloadMenu />
        <ShareMenu onManageAccess={() => onManage("access")} />
      </div>
      <p
        suppressHydrationWarning
        className="truncate text-[0.8125rem] leading-5 text-muted-foreground tabular-nums"
      >
        {formatTimeAgo(item.createdAt)} ·{" "}
        {isOwner ? (
          <button
            type="button"
            className="rounded-sm underline-offset-4 transition-colors duration-150 outline-none hover:text-foreground hover:underline focus-visible:ring-3 focus-visible:ring-ring/50"
            onClick={() => onManage("viewers")}
          >
            {views}
          </button>
        ) : (
          views
        )}
        {isOwner && item.access !== "link"
          ? ` · ${ACCESS_DETAILS[item.access].label}`
          : null}
      </p>
    </header>
  );
}
