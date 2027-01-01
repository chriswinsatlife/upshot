import { count, eq } from "drizzle-orm";
import { env } from "cloudflare:workers";
import type { Upload } from "@/db/schema";
import type { Transcript } from "@/lib/transcript";
import { db } from "@/db";
import { comments, likes, reactions, uploads, viewEvents } from "@/db/schema";
import { parseTranscript } from "@/lib/transcript";

export const WORKER_VERSION = "1.2.0";

export interface Author {
  name: string;
  avatar: string | null;
}

export function getAuthor(): Author | null {
  const name = Reflect.get(env, "AUTHOR_NAME");
  const avatar = Reflect.get(env, "AUTHOR_AVATAR");
  if (typeof name !== "string" || !name) return null;
  return { name, avatar: typeof avatar === "string" && avatar ? avatar : null };
}

export async function getUploadById(id: string): Promise<Upload | null> {
  // Migrate generated-code shares before reading the new access column,
  // including deployments where the SQL migration already added it as link.
  await ensureSchema();
  const row = await db.query.uploads.findFirst({ where: eq(uploads.id, id) });

  if (!row) return null;

  return {
    ...row,
    mediaType:
      row.mediaType ||
      (row.contentType.startsWith("video/") ? "video" : "image"),
  };
}

/** Transcript sidecar from R2, already validated; null when absent. */
export async function getTranscript(
  upload: Upload,
): Promise<Transcript | null> {
  if (!upload.transcriptKey) return null;
  const object = await env.BUCKET.get(upload.transcriptKey);
  if (!object) return null;
  try {
    return parseTranscript(await object.json());
  } catch {
    return null;
  }
}

let schemaIsCurrent = false;

export async function ensureSchema(): Promise<Array<string>> {
  if (schemaIsCurrent) return [];
  const applied = await applySchema();
  schemaIsCurrent = true;
  return applied;
}

async function applySchema(): Promise<Array<string>> {
  const applied: Array<string> = [];
  const addColumns = async (
    table: string,
    columns: Array<[name: string, definition: string]>,
  ) => {
    const columnNames = async () => {
      const { results } = await env.DB.prepare(
        `PRAGMA table_info(${table})`,
      ).all<{ name: string }>();
      return new Set(results.map((row) => row.name));
    };
    const names = await columnNames();
    for (const [name, definition] of columns) {
      if (names.has(name)) continue;
      try {
        await env.DB.exec(
          `ALTER TABLE ${table} ADD COLUMN ${name} ${definition}`,
        );
        applied.push(`${table}.${name}`);
      } catch (error) {
        if (!(await columnNames()).has(name)) throw error;
      }
    }
    return names;
  };

  await env.DB.exec(
    "CREATE TABLE IF NOT EXISTS uploads (id TEXT PRIMARY KEY, filename TEXT NOT NULL, content_type TEXT NOT NULL, size INTEGER NOT NULL, width INTEGER, height INTEGER, r2_key TEXT NOT NULL, created_at TEXT NOT NULL DEFAULT (datetime('now')), media_type TEXT NOT NULL DEFAULT 'image', duration REAL)",
  );
  await env.DB.exec(
    "CREATE INDEX IF NOT EXISTS idx_uploads_created_at ON uploads(created_at DESC)",
  );

  const uploadColumns = await addColumns("uploads", [
    ["media_type", "TEXT NOT NULL DEFAULT 'image'"],
    ["duration", "REAL"],
    ["title", "TEXT"],
    ["poster_key", "TEXT"],
    ["transcript_key", "TEXT"],
    ["storyboard_key", "TEXT"],
    ["storyboard_meta", "TEXT"],
    ["chapters", "TEXT"],
    ["summary", "TEXT"],
    ["views", "INTEGER NOT NULL DEFAULT 0"],
    ["social_enabled", "INTEGER NOT NULL DEFAULT 1"],
    ["access", "TEXT NOT NULL DEFAULT 'link'"],
    ["password_hash", "TEXT"],
    ["settings", "TEXT"],
    ["audio_key", "TEXT"],
  ]);

  if (uploadColumns.has("access_hash")) {
    // The desktop app previously reserved 32-character IDs for private shares.
    // Consume the legacy verifier once so an owner can later rotate it or
    // change access without a cold start undoing their selection.
    await env.DB.prepare(
      `UPDATE uploads SET access = 'password',
       password_hash = 'code:' || coalesce(access_hash, ''), access_hash = NULL
       WHERE length(id) = 32 AND password_hash IS NULL`,
    ).run();
  }

  await env.DB.exec(
    "CREATE TABLE IF NOT EXISTS comments (id TEXT PRIMARY KEY, upload_id TEXT NOT NULL, viewer_id TEXT NOT NULL, author_name TEXT NOT NULL, author_avatar TEXT, text TEXT NOT NULL, timestamp REAL, created_at TEXT NOT NULL DEFAULT (datetime('now')))",
  );
  await env.DB.exec(
    "CREATE INDEX IF NOT EXISTS idx_comments_upload_id ON comments(upload_id)",
  );

  await addColumns("comments", [
    ["author_avatar", "TEXT"],
    ["parent_id", "TEXT"],
    ["media_key", "TEXT"],
    ["media_type", "TEXT"],
    ["media_duration", "REAL"],
  ]);

  await env.DB.exec(
    "CREATE TABLE IF NOT EXISTS likes (upload_id TEXT NOT NULL, viewer_id TEXT NOT NULL, created_at TEXT NOT NULL DEFAULT (datetime('now')), PRIMARY KEY (upload_id, viewer_id))",
  );

  await env.DB.exec(
    "CREATE TABLE IF NOT EXISTS reactions (id TEXT PRIMARY KEY, upload_id TEXT NOT NULL, viewer_id TEXT NOT NULL, author_name TEXT NOT NULL, author_avatar TEXT, emoji TEXT NOT NULL, timestamp REAL NOT NULL, created_at TEXT NOT NULL DEFAULT (datetime('now')))",
  );
  await env.DB.exec(
    "CREATE INDEX IF NOT EXISTS idx_reactions_upload_id ON reactions(upload_id)",
  );

  await env.DB.exec(
    "CREATE TABLE IF NOT EXISTS view_events (id TEXT PRIMARY KEY, upload_id TEXT NOT NULL, country TEXT, city TEXT, referrer TEXT, device TEXT, created_at TEXT NOT NULL DEFAULT (datetime('now')))",
  );
  await env.DB.exec(
    "CREATE INDEX IF NOT EXISTS idx_view_events_upload_id ON view_events(upload_id)",
  );

  await addColumns("view_events", [
    ["viewer_id", "TEXT"],
    ["viewer_name", "TEXT"],
    ["viewer_avatar", "TEXT"],
    ["watched", "REAL"],
    ["furthest", "REAL"],
  ]);

  await env.DB.exec(
    "CREATE TABLE IF NOT EXISTS attempts (id TEXT PRIMARY KEY, key TEXT NOT NULL, at INTEGER NOT NULL)",
  );
  await env.DB.exec(
    "CREATE INDEX IF NOT EXISTS idx_attempts_key ON attempts(key)",
  );

  await env.DB.batch([
    env.DB.prepare(`CREATE TABLE IF NOT EXISTS watch_sessions (
      upload_id TEXT NOT NULL REFERENCES uploads(id) ON DELETE CASCADE,
      session_id TEXT NOT NULL, watched INTEGER NOT NULL DEFAULT 0,
      clicked INTEGER NOT NULL DEFAULT 0, started TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP,
      PRIMARY KEY(upload_id, session_id))`),
    env.DB.prepare(`CREATE TABLE IF NOT EXISTS video_actions (
      upload_id TEXT PRIMARY KEY REFERENCES uploads(id) ON DELETE CASCADE,
      label TEXT NOT NULL, url TEXT NOT NULL)`),
  ]);
  return applied;
}

const SHARE_ID_ALPHABET = "abcdefghijklmnopqrstuvwxyz0123456789";
const SHARE_ID_LENGTH = 16;

export function createShareId(): string {
  const limit = 256 - (256 % SHARE_ID_ALPHABET.length);
  let id = "";
  while (id.length < SHARE_ID_LENGTH) {
    for (const byte of crypto.getRandomValues(new Uint8Array(32))) {
      if (byte < limit && id.length < SHARE_ID_LENGTH) {
        id += SHARE_ID_ALPHABET[byte % SHARE_ID_ALPHABET.length];
      }
    }
  }
  return id;
}

export async function deleteUpload(upload: Upload): Promise<void> {
  const commentMedia = await db
    .select({ key: comments.mediaKey })
    .from(comments)
    .where(eq(comments.uploadId, upload.id));
  const keys = [
    upload.r2Key,
    upload.posterKey,
    upload.transcriptKey,
    upload.storyboardKey,
    upload.audioKey,
    ...commentMedia.map((row) => row.key),
  ].filter((key): key is string => Boolean(key));
  for (let start = 0; start < keys.length; start += 1000) {
    await env.BUCKET.delete(keys.slice(start, start + 1000));
  }
  await db.batch([
    db.delete(comments).where(eq(comments.uploadId, upload.id)),
    db.delete(likes).where(eq(likes.uploadId, upload.id)),
    db.delete(reactions).where(eq(reactions.uploadId, upload.id)),
    db.delete(viewEvents).where(eq(viewEvents.uploadId, upload.id)),
    db.delete(uploads).where(eq(uploads.id, upload.id)),
  ]);
}

/**
 * Like total for a share. Tolerates the likes table not existing yet
 * (fresh deployment before any API call has run ensureSchema) so the
 * page loader stays fast and never 500s over a count.
 */
export async function getLikeCount(uploadId: string): Promise<number> {
  try {
    const [row] = await db
      .select({ total: count() })
      .from(likes)
      .where(eq(likes.uploadId, uploadId));
    return row.total;
  } catch {
    return 0;
  }
}

export function isVideoContentType(contentType: string): boolean {
  return contentType.startsWith("video/");
}
