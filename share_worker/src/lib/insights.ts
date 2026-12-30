export interface Viewer {
  id: string;
  name: string | null;
  avatar: string | null;
  country: string | null;
  device: string | null;
  visits: number;
  watched: number | null;
  furthest: number | null;
  lastSeen: string;
}

export interface Insights {
  views: number;
  comments: number;
  reactions: number;
  watchedSeconds: number | null;
  finishedShare: number | null;
  viewers: Array<Viewer>;
  daily: Array<{ day: string; views: number }>;
  retention: Array<{ position: number; share: number }>;
  countries: Array<{ name: string; views: number }>;
  sources: Array<{ name: string; views: number }>;
  devices: Array<{ name: string; views: number }>;
}
