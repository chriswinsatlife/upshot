import { ChevronRightIcon, XIcon } from "lucide-react";
import { AccessPanel } from "./access-panel";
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

export type RailMode = "viewer" | "manage";
export type ManageTab = "insights" | "access" | "settings";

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
      <div className="flex shrink-0 items-center border-b pe-2">
        <TabsList
          indicator="underline"
          className="flex h-12 w-full flex-1 after:hidden"
        >
          {tabs.map(({ value: name, label, count }) => (
            <TabsTrigger
              key={name}
              value={name}
              className="h-full flex-1 gap-1.5 py-0"
            >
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
  { value: "insights", label: "Insights", panel: <InsightsPanel /> },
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

export function useViewerTabs(): Array<"comments" | "summary" | "transcript"> {
  const { item, canComment, settings, isOwner } = useShare();
  const isVideo = item.kind === "video";
  return [
    ...(canComment ? (["comments"] as const) : []),
    ...(isVideo &&
    ((settings.summary && (item.summary || isOwner)) ||
      item.chapters.length > 0)
      ? (["summary"] as const)
      : []),
    ...(item.transcript ? (["transcript"] as const) : []),
  ];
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

  const panels: Record<(typeof available)[number], RailTab> = {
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
