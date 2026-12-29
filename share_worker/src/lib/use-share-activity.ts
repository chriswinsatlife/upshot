import { useCallback, useEffect, useState } from "react";
import type { Comment, Reaction } from "@/db/schema";

async function send<T>(
  url: string,
  method: "GET" | "POST" | "PATCH" | "DELETE",
  body?: unknown,
): Promise<T | null> {
  try {
    const response = await fetch(url, {
      method,
      headers: body ? { "Content-Type": "application/json" } : undefined,
      body: body ? JSON.stringify(body) : undefined,
    });
    return response.ok ? await response.json() : null;
  } catch {
    return null;
  }
}

/**
 * Comments and reactions on one share, held above the panel so the
 * player timeline and the Comments tab always show the same list. Every
 * change resolves false when the server refused it.
 */
export function useShareActivity(
  uploadId: string,
  { enabled, withReactions }: { enabled: boolean; withReactions: boolean },
) {
  const [comments, setComments] = useState<Array<Comment>>([]);
  const [reactions, setReactions] = useState<Array<Reaction>>([]);
  const [loading, setLoading] = useState(true);
  const commentsUrl = `/api/comments/${uploadId}`;
  const reactionsUrl = `/api/reactions/${uploadId}`;

  useEffect(() => {
    if (!enabled) return;
    let current = true;
    void Promise.all([
      send<{ comments: Array<Comment> }>(commentsUrl, "GET"),
      withReactions
        ? send<{ reactions: Array<Reaction> }>(reactionsUrl, "GET")
        : null,
    ]).then(([commentData, reactionData]) => {
      if (!current) return;
      if (commentData) setComments(commentData.comments);
      if (reactionData) setReactions(reactionData.reactions);
      setLoading(false);
    });
    return () => {
      current = false;
    };
  }, [enabled, withReactions, commentsUrl, reactionsUrl]);

  const addComment = useCallback(
    async (text: string, timestamp: number | null) => {
      const data = await send<{ comment: Comment }>(commentsUrl, "POST", {
        text,
        timestamp,
      });
      if (data) setComments((list) => [...list, data.comment]);
      return data !== null;
    },
    [commentsUrl],
  );

  const editComment = useCallback(
    async (commentId: string, text: string) => {
      const data = await send<{ comment: Comment }>(commentsUrl, "PATCH", {
        commentId,
        text,
      });
      if (data) {
        setComments((list) =>
          list.map((item) => (item.id === commentId ? data.comment : item)),
        );
      }
      return data !== null;
    },
    [commentsUrl],
  );

  const deleteComment = useCallback(
    async (commentId: string) => {
      const data = await send(commentsUrl, "DELETE", { commentId });
      if (data) {
        setComments((list) => list.filter((item) => item.id !== commentId));
      }
      return data !== null;
    },
    [commentsUrl],
  );

  const addReaction = useCallback(
    async (emoji: string, timestamp: number) => {
      const data = await send<{ reaction: Reaction }>(reactionsUrl, "POST", {
        emoji,
        timestamp,
      });
      if (data) setReactions((list) => [...list, data.reaction]);
      return data !== null;
    },
    [reactionsUrl],
  );

  const deleteReaction = useCallback(
    async (reactionId: string) => {
      const data = await send(reactionsUrl, "DELETE", { reactionId });
      if (data) {
        setReactions((list) => list.filter((item) => item.id !== reactionId));
      }
      return data !== null;
    },
    [reactionsUrl],
  );

  return {
    comments,
    reactions,
    loading,
    addComment,
    editComment,
    deleteComment,
    addReaction,
    deleteReaction,
  };
}

export type ShareActivity = ReturnType<typeof useShareActivity>;
