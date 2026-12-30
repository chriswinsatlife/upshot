export interface Insights {
  views: number;
  comments: number;
  reactions: number;
  watchedSeconds: number | null;
  finishedShare: number | null;
  daily: Array<{ day: string; views: number }>;
  retention: Array<{ position: number; share: number }>;
  countries: Array<{ name: string; views: number }>;
  sources: Array<{ name: string; views: number }>;
  devices: Array<{ name: string; views: number }>;
}
