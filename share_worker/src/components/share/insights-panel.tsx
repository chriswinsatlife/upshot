import { Suspense, lazy, useEffect, useState } from "react";
import type { ReactNode } from "react";
import type { Insights } from "@/lib/insights";
import { Button } from "@/kobra/ui/button";
import { Empty, EmptyContent, EmptyHeader, EmptyTitle } from "@/kobra/ui/empty";
import { Skeleton } from "@/kobra/ui/skeleton";
import { formatDuration } from "@/lib/format";
import { send } from "@/lib/send";
import { useShare } from "@/lib/use-share";

const DailyViewsChart = lazy(() =>
  import("./insights-charts").then((module) => ({
    default: module.DailyViewsChart,
  })),
);
const RetentionChart = lazy(() =>
  import("./insights-charts").then((module) => ({
    default: module.RetentionChart,
  })),
);

function Stat({ label, value }: { label: string; value: string }) {
  return (
    <div className="grid gap-0.5 bg-background p-3">
      <dt className="text-[0.8125rem] text-muted-foreground">{label}</dt>
      <dd className="text-xl leading-7 font-bold tabular-nums">{value}</dd>
    </div>
  );
}

function Section({ title, children }: { title: string; children: ReactNode }) {
  return (
    <section className="grid gap-2.5">
      <h2 className="text-sm font-bold">{title}</h2>
      {children}
    </section>
  );
}

function RankedList({ rows }: { rows: Insights["countries"] }) {
  const most = Math.max(...rows.map((row) => row.views));
  return (
    <ul className="grid gap-1">
      {rows.map((row) => (
        <li
          key={row.name}
          className="relative isolate flex h-8 items-center justify-between gap-3 px-2.5 text-sm"
        >
          <span
            aria-hidden
            className="absolute inset-y-0 start-0 -z-10 rounded-md bg-muted"
            style={{ width: `${(row.views / most) * 100}%` }}
          />
          <span className="truncate">{row.name}</span>
          <span className="text-muted-foreground tabular-nums">
            {row.views}
          </span>
        </li>
      ))}
    </ul>
  );
}

const percent = (share: number | null) =>
  share === null ? "–" : `${Math.round(share * 100)}%`;

export function InsightsPanel() {
  const { item } = useShare();
  const [insights, setInsights] = useState<Insights | null>(null);
  const [error, setError] = useState<string | null>(null);
  const [attempt, setAttempt] = useState(0);

  useEffect(() => {
    let current = true;
    void send<Insights>(`/api/insights/${item.id}`, "GET").then((result) => {
      if (!current) return;
      if (result.ok) setInsights(result.data);
      else setError(result.error);
    });
    return () => {
      current = false;
    };
  }, [item.id, attempt]);

  if (error) {
    return (
      <Empty>
        <EmptyHeader>
          <EmptyTitle>{error}</EmptyTitle>
        </EmptyHeader>
        <EmptyContent>
          <Button
            variant="outline"
            onClick={() => {
              setError(null);
              setAttempt(attempt + 1);
            }}
          >
            Try again
          </Button>
        </EmptyContent>
      </Empty>
    );
  }
  if (!insights) {
    return (
      <div className="grid gap-4 p-4">
        <Skeleton className="h-36 w-full" />
        <Skeleton className="h-32 w-full" />
        <Skeleton className="h-32 w-full" />
      </div>
    );
  }

  const isVideo = item.kind === "video";
  const chart = <Skeleton className="h-32 w-full" />;
  return (
    <div className="grid min-h-0 flex-1 auto-rows-max content-start gap-6 overflow-y-auto p-4">
      <dl className="grid grid-cols-2 gap-px overflow-hidden rounded-lg border bg-border">
        <Stat label="Views" value={String(insights.views)} />
        <Stat
          label="Interactions"
          value={String(insights.comments + insights.reactions)}
        />
        {isVideo ? (
          <>
            <Stat
              label="Average watched"
              value={
                insights.watchedSeconds === null
                  ? "–"
                  : formatDuration(insights.watchedSeconds)
              }
            />
            <Stat label="Finished" value={percent(insights.finishedShare)} />
          </>
        ) : null}
      </dl>
      <Section title="Last 14 days">
        <Suspense fallback={chart}>
          <DailyViewsChart daily={insights.daily} />
        </Suspense>
      </Section>
      {isVideo && item.duration && insights.retention.length > 0 ? (
        <Section title="Retention">
          <Suspense fallback={chart}>
            <RetentionChart
              retention={insights.retention}
              duration={item.duration}
            />
          </Suspense>
        </Section>
      ) : null}
      {insights.sources.length > 0 ? (
        <>
          <Section title="Sources">
            <RankedList rows={insights.sources} />
          </Section>
          <Section title="Countries">
            <RankedList rows={insights.countries} />
          </Section>
          <Section title="Devices">
            <RankedList rows={insights.devices} />
          </Section>
        </>
      ) : null}
    </div>
  );
}
