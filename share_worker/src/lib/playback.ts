export type PlayedRange = [start: number, end: number];

// The browser already excludes seeks and repeated playback in a single player.
// Merge earlier ranges only when resuming the same visit in another player.
export function playedRanges(
  video: HTMLVideoElement,
  previous: Array<PlayedRange> = [],
): Array<PlayedRange> {
  const ranges = video.played;
  const current = Array.from({ length: ranges.length }, (_, i): PlayedRange => [
    ranges.start(i),
    ranges.end(i),
  ]);
  if (!previous.length) return current;
  const sorted = current.concat(previous).sort(([a], [b]) => a - b);
  const merged: Array<PlayedRange> = [];
  for (const [start, end] of sorted) {
    const last = merged.at(-1);
    if (last && start <= last[1]) last[1] = Math.max(last[1], end);
    else merged.push([start, end]);
  }
  return merged;
}

export function playedSeconds(ranges: Array<PlayedRange>): number {
  return ranges.reduce((sum, [start, end]) => sum + end - start, 0);
}
