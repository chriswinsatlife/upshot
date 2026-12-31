import {
  createContext,
  use,
  useCallback,
  useEffect,
  useMemo,
  useRef,
  useState,
} from "react";
import type { ReactNode } from "react";
import type { Comment, Reaction } from "@/db/schema";
import type { ChapterMark } from "@/lib/chapters";
import type { Result } from "@/lib/send";
import type { AccessLevel, ShareSettings } from "@/lib/share-settings";
import type { OpenShare, Participant, SharedItem } from "@/lib/share-types";
import { toast } from "@/kobra/ui/toast";
import { parseChapters } from "@/lib/chapters";
import { send } from "@/lib/send";

export interface NewComment {
  text: string;
  timestamp: number | null;
  parentId?: string | null;
  guestName?: string;
  recording?: { file: Blob; kind: "audio" | "video"; seconds: number };
}

interface ShareChanges {
  title?: string;
  summary?: string;
  chapters?: Array<ChapterMark>;
  access?: AccessLevel;
  password?: string;
  settings?: Partial<ShareSettings>;
  cue?: { index: number; text: string };
}

function applyChanges(item: SharedItem, changes: ShareChanges): SharedItem {
  const { title, summary, chapters, access, password, cue } = changes;
  const edited = cue && item.transcript?.cues.at(cue.index);
  return {
    ...item,
    title: title ?? item.title,
    summary: summary === undefined ? item.summary : summary || null,
    chapters: chapters
      ? parseChapters(JSON.stringify(chapters), item.duration)
      : item.chapters,
    access: access ?? item.access,
    hasPassword: item.hasPassword || password !== undefined,
    transcript:
      cue && edited && item.transcript
        ? {
            words: item.transcript.words?.filter(
              (word) => word.end <= edited.start || word.start >= edited.end,
            ),
            cues: item.transcript.cues.map((line, index) =>
              index === cue.index ? { ...line, text: cue.text } : line,
            ),
          }
        : item.transcript,
  };
}

function useShareState(initial: OpenShare) {
  const [item, setItem] = useState(initial.item);
  const [settings, setSettings] = useState(initial.settings);
  const [participant, setParticipant] = useState(initial.participant);
  const [comments, setComments] = useState<Array<Comment>>([]);
  const [reactions, setReactions] = useState<Array<Reaction>>([]);
  const [loading, setLoading] = useState(true);
  const { id } = item;
  const canComment = settings.comments;
  const canReact = settings.reactions && item.kind === "video";

  useEffect(() => {
    let current = true;
    void Promise.all([
      canComment
        ? send<{ comments: Array<Comment> }>(`/api/comments/${id}`, "GET")
        : null,
      canReact
        ? send<{ reactions: Array<Reaction> }>(`/api/reactions/${id}`, "GET")
        : null,
    ]).then(([commentResult, reactionResult]) => {
      if (!current) return;
      if (commentResult?.ok) setComments(commentResult.data.comments);
      if (reactionResult?.ok) setReactions(reactionResult.data.reactions);
      setLoading(false);
    });
    return () => {
      current = false;
    };
  }, [id, canComment, canReact]);

  const report = useCallback(
    <T,>(result: Result<T>): result is { ok: true; data: T } => {
      if (!result.ok) toast({ message: result.error, state: "error" });
      return result.ok;
    },
    [],
  );

  const addComment = useCallback(
    async ({ recording, ...comment }: NewComment) => {
      let body: FormData | object = comment;
      if (recording) {
        const form = new FormData();
        form.set("file", recording.file, `comment.${recording.kind}`);
        form.set(
          "comment",
          JSON.stringify({
            ...comment,
            mediaType: recording.kind,
            mediaDuration: recording.seconds,
          }),
        );
        body = form;
      }
      const result = await send<{ comment: Comment; participant: Participant }>(
        `/api/comments/${id}`,
        "POST",
        body,
      );
      if (!report(result)) return null;
      setComments((list) => [...list, result.data.comment]);
      setParticipant(result.data.participant);
      return result.data.comment;
    },
    [id, report],
  );

  const editComment = useCallback(
    async (commentId: string, text: string) => {
      const result = await send<{ comment: Comment }>(
        `/api/comments/${id}`,
        "PATCH",
        { commentId, text },
      );
      if (!report(result)) return false;
      setComments((list) =>
        list.map((entry) =>
          entry.id === commentId ? result.data.comment : entry,
        ),
      );
      return true;
    },
    [id, report],
  );

  const deleteComment = useCallback(
    async (commentId: string) => {
      const result = await send<{ deleted: Array<string> }>(
        `/api/comments/${id}`,
        "DELETE",
        { commentId },
      );
      if (!report(result)) return;
      const deleted = new Set(result.data.deleted);
      setComments((list) => list.filter((entry) => !deleted.has(entry.id)));
    },
    [id, report],
  );

  const addReaction = useCallback(
    async (emoji: string, timestamp: number) => {
      const result = await send<{
        reaction: Reaction;
        participant: Participant;
      }>(`/api/reactions/${id}`, "POST", { emoji, timestamp });
      if (!report(result)) return;
      setReactions((list) => [...list, result.data.reaction]);
      setParticipant(result.data.participant);
    },
    [id, report],
  );

  const deleteReaction = useCallback(
    async (reactionId: string) => {
      const result = await send(`/api/reactions/${id}`, "DELETE", {
        reactionId,
      });
      if (!report(result)) return;
      setReactions((list) => list.filter((entry) => entry.id !== reactionId));
    },
    [id, report],
  );

  const measure = useCallback((video: HTMLVideoElement) => {
    const { videoWidth, videoHeight, duration } = video;
    setItem((current) => ({
      ...current,
      width: current.width ?? (videoWidth || null),
      height: current.height ?? (videoHeight || null),
      duration:
        current.duration ?? (Number.isFinite(duration) ? duration : null),
    }));
  }, []);

  const saveQueue = useRef(Promise.resolve(true));
  const save = useCallback(
    (changes: ShareChanges) => {
      // Settings patches read and merge the previously saved settings. Send
      // them in click order so fast toggles cannot overwrite one another.
      const persist = async () => {
        const result = await send<{
          visible: Partial<
            Pick<SharedItem, "summary" | "chapters" | "transcript">
          >;
        }>(`/api/shares/${id}`, "PATCH", changes);
        if (!report(result)) return false;
        setItem((current) => ({
          ...applyChanges(current, changes),
          ...result.data.visible,
        }));
        if (changes.settings) {
          setSettings((current) => ({ ...current, ...changes.settings }));
        }
        return true;
      };
      saveQueue.current = saveQueue.current.then(persist, persist);
      return saveQueue.current;
    },
    [id, report],
  );

  return useMemo(
    () => ({
      ...initial,
      item,
      settings,
      participant,
      comments,
      reactions,
      loading,
      canComment,
      canReact,
      canParticipate:
        participant !== null || settings.guests || initial.providers.length > 0,
      needsSignIn: participant === null && !settings.guests,
      addComment,
      editComment,
      deleteComment,
      addReaction,
      deleteReaction,
      measure,
      save,
    }),
    [
      initial,
      item,
      settings,
      participant,
      comments,
      reactions,
      loading,
      canComment,
      canReact,
      addComment,
      editComment,
      deleteComment,
      addReaction,
      deleteReaction,
      measure,
      save,
    ],
  );
}

type Share = ReturnType<typeof useShareState>;

const ShareContext = createContext<Share | null>(null);

export function ShareProvider({
  share,
  children,
}: {
  share: OpenShare;
  children: ReactNode;
}) {
  return <ShareContext value={useShareState(share)}>{children}</ShareContext>;
}

export function useShare(): Share {
  const share = use(ShareContext);
  if (!share) throw new Error("useShare needs a ShareProvider");
  return share;
}
