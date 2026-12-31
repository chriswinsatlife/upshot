import { ChevronRightIcon, XIcon } from "lucide-react";
import { AccessPanel } from "./access-panel";
import { ChaptersPanel } from "./chapters-panel";
import { CommentsPanel } from "./comments-panel";
import { InsightsPanel } from "./insights-panel";
import { OwnerSignIn } from "./owner-sign-in";
import { SettingsPanel } from "./settings-panel";
import { SummaryPanel } from "./summary-panel";
import { TranscriptPanel } from "./transcript-panel";
import type { ReactNode } from "react";
import { useShare } from "@/lib/use-share";
import { Tabs, TabsContent, TabsList, TabsTrigger } from "@/kobra/ui/tabs";
import { Button } from "@/kobra/ui/button";
import { cn } from "@/lib/utils";

const UNDERLINE =
  "[&_.tabs-bar]:w-[calc(var(--tab-width)-1rem)]! [&_.tabs-bar]:ms-[-0.25rem]";

export type RailMode = "viewer" | "manage";
export type ManageTab = "viewers" | "access" | "settings";

interface RailTab {
  value: string;
  label: string;
  count?: number;
  panel: ReactNode;
}

function RailTabs({
  tabs,
  value,
  onValueChange,
  action,
}: {
  tabs: Array<RailTab>;
  value: string;
  onValueChange: (value: string) => void;
  action: ReactNode;
}) {
  return (
    <Tabs
      value={value}
      onValueChange={(next) => onValueChange(String(next))}
      className="flex h-full min-h-0 flex-col gap-0"
    >
      <div className="flex shrink-0 items-center justify-between gap-1 ps-2 pe-2">
        <TabsList
          indicator="underline"
          className={cn("after:hidden", UNDERLINE)}
        >
          {tabs.map(({ value: name, label, count }) => (
            <TabsTrigger key={name} value={name} className="gap-1.5 px-2">
              {label}
              {count ? (
                <span className="text-xs text-muted-foreground tabular-nums">
                  {count}
                </span>
              ) : null}
            </TabsTrigger>
          ))}
        </TabsList>
        {action}
      </div>
      {tabs.map(({ value: name, panel }) => (
        <TabsContent
          key={name}
          value={name}
          className="flex min-h-0 flex-1 flex-col"
        >
          {panel}
        </TabsContent>
      ))}
    </Tabs>
  );
}

const MANAGE_TABS: Array<RailTab> = [
  { value: "viewers", label: "Viewers", panel: <InsightsPanel /> },
  { value: "access", label: "Access", panel: <AccessPanel /> },
  { value: "settings", label: "Settings", panel: <SettingsPanel /> },
];

const SIGN_IN_TABS: Array<RailTab> = [
  {
    value: "access",
    label: "Owner",
    panel: (
      <div className="grid content-start gap-3 p-4">
        <p className="text-sm text-pretty text-muted-foreground">
          The upload token is in Upshot, under Settings, Cloud.
        </p>
        <OwnerSignIn autoFocus />
      </div>
    ),
  },
];

type ViewerTab = "chapters" | "transcript" | "comments" | "summary";

export function useViewerTabs(): Array<ViewerTab> {
  const { item, canComment, settings, isOwner } = useShare();
  const tabs: Record<ViewerTab, boolean> = {
    chapters: item.chapters.length > 0,
    transcript: item.transcript !== null,
    comments: canComment,
    summary:
      item.kind === "video" &&
      settings.summary &&
      (Boolean(item.summary) || isOwner),
  };
  return (Object.keys(tabs) as Array<ViewerTab>).filter((name) => tabs[name]);
}

export function Rail({
  mode,
  tab,
  onTabChange,
  onHide,
  onLeaveManage,
  highlightedId,
  composerRef,
}: {
  mode: RailMode;
  tab: string;
  onTabChange: (tab: string) => void;
  onHide: () => void;
  onLeaveManage: () => void;
  highlightedId: string | null;
  composerRef: React.Ref<HTMLTextAreaElement>;
}) {
  const { comments, isOwner } = useShare();
  const available = useViewerTabs();

  if (mode === "manage") {
    const tabs = isOwner ? MANAGE_TABS : SIGN_IN_TABS;
    return (
      <RailTabs
        tabs={tabs}
        value={tabs.some(({ value }) => value === tab) ? tab : tabs[0].value}
        onValueChange={onTabChange}
        action={
          <Button
            variant="ghost"
            size="icon"
            aria-label="Close"
            onClick={onLeaveManage}
          >
            <XIcon />
          </Button>
        }
      />
    );
  }

  const panels: Record<ViewerTab, RailTab> = {
    chapters: {
      value: "chapters",
      label: "Chapters",
      panel: <ChaptersPanel />,
    },
    comments: {
      value: "comments",
      label: "Comments",
      count: comments.length,
      panel: (
        <CommentsPanel
          highlightedId={highlightedId}
          composerRef={composerRef}
        />
      ),
    },
    summary: { value: "summary", label: "Summary", panel: <SummaryPanel /> },
    transcript: {
      value: "transcript",
      label: "Transcript",
      panel: <TranscriptPanel />,
    },
  };
  return (
    <RailTabs
      tabs={available.map((name) => panels[name])}
      value={available.some((name) => name === tab) ? tab : available[0]}
      onValueChange={onTabChange}
      action={
        <Button
          variant="ghost"
          size="icon"
          aria-label="Hide sidebar"
          className="max-lg:hidden"
          onClick={onHide}
        >
          <ChevronRightIcon />
        </Button>
      }
    />
  );
}
