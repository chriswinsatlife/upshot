import type { Chapter } from "@/lib/chapters";
import type { AccessLevel, ShareSettings } from "@/lib/share-settings";
import type { StoryboardMeta } from "@/lib/storyboard";
import type { Transcript } from "@/lib/transcript";

export type ProviderId = "github" | "google";

export interface Person {
  name: string;
  avatar: string | null;
}

export interface Participant extends Person {
  sub: string;
}

export interface SharedItem {
  id: string;
  title: string;
  kind: "video" | "image";
  contentType: string;
  size: number;
  width: number | null;
  height: number | null;
  duration: number | null;
  createdAt: string;
  views: number;
  summary: string | null;
  chapters: Array<Chapter>;
  storyboard: StoryboardMeta | null;
  transcript: Transcript | null;
  hasPoster: boolean;
  hasAudio: boolean;
  access: AccessLevel;
  hasPassword: boolean;
}

export interface OpenShare {
  status: "open";
  item: SharedItem;
  settings: ShareSettings;
  author: Person | null;
  origin: string;
  likes: number;
  isOwner: boolean;
  participant: Participant | null;
  providers: Array<ProviderId>;
}

export interface ClosedShare {
  status: "password" | "private";
  id: string;
}

export type ShareResult = OpenShare | ClosedShare;
