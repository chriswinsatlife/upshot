import { Area, AreaChart, Bar, BarChart, XAxis, YAxis } from "recharts";
import type { Insights } from "@/lib/insights";
import {
  ChartContainer,
  ChartTooltip,
  ChartTooltipContent,
} from "@/kobra/ui/chart";
import { formatDuration } from "@/lib/format";

const CONFIG = {
  views: { label: "Views", color: "var(--foreground)" },
  share: { label: "Still watching", color: "var(--foreground)" },
};

function AxisEnds({ start, end }: { start: string; end: string }) {
  return (
    <div className="flex justify-between text-xs text-muted-foreground tabular-nums">
      <span>{start}</span>
      <span>{end}</span>
    </div>
  );
}

function dayLabel(day: string): string {
  return new Date(`${day}T00:00:00Z`).toLocaleDateString("en", {
    month: "short",
    day: "numeric",
    timeZone: "UTC",
  });
}

export function DailyViewsChart({ daily }: { daily: Insights["daily"] }) {
  const first = daily.at(0);
  const last = daily.at(-1);
  return (
    <>
      <ChartContainer config={CONFIG} className="aspect-auto h-32 w-full">
        <BarChart
          data={daily}
          margin={{ top: 4, right: 0, bottom: 0, left: 0 }}
        >
          <ChartTooltip
            content={
              <ChartTooltipContent
                labelFormatter={(label) => dayLabel(String(label))}
              />
            }
          />
          <Bar dataKey="views" fill="var(--color-views)" radius={3} />
        </BarChart>
      </ChartContainer>
      {first && last ? (
        <AxisEnds start={dayLabel(first.day)} end={dayLabel(last.day)} />
      ) : null}
    </>
  );
}

export function RetentionChart({
  retention,
  duration,
}: {
  retention: Insights["retention"];
  duration: number;
}) {
  const points = retention.map(({ position, share }) => ({
    time: position * duration,
    share: Math.round(share * 100),
  }));
  return (
    <>
      <ChartContainer config={CONFIG} className="aspect-auto h-32 w-full">
        <AreaChart
          data={points}
          margin={{ top: 4, right: 0, bottom: 0, left: 0 }}
        >
          <XAxis
            hide
            dataKey="time"
            type="number"
            domain={[0, duration]}
            ticks={[0, duration]}
          />
          <YAxis hide domain={[0, 100]} />
          <ChartTooltip
            content={
              <ChartTooltipContent
                labelFormatter={(_, payload) =>
                  formatDuration(Number(payload.at(0)?.payload.time ?? 0))
                }
                formatter={(value) => `${String(value)}% still watching`}
              />
            }
          />
          <Area
            dataKey="share"
            type="monotone"
            stroke="var(--color-share)"
            strokeWidth={2}
            fill="var(--color-share)"
            fillOpacity={0.08}
          />
        </AreaChart>
      </ChartContainer>
      <AxisEnds start={formatDuration(0)} end={formatDuration(duration)} />
    </>
  );
}
