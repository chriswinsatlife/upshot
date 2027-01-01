import assert from "node:assert/strict";
import { AsyncLocalStorage } from "node:async_hooks";
import { existsSync, statSync } from "node:fs";
import { registerHooks } from "node:module";
import { resolve } from "node:path";
import { DatabaseSync } from "node:sqlite";
import { test } from "node:test";
import { fileURLToPath, pathToFileURL } from "node:url";

interface TestD1PreparedStatement {
  all: <T>() => Promise<{ results: Array<T> }>;
}

interface TestD1Database {
  exec: (sql: string) => Promise<void>;
  prepare: (sql: string) => TestD1PreparedStatement;
}

interface TestCloudflareEnv {
  DB: TestD1Database;
}

const cloudflareEnvStore = {
  current: {
    DB: {
      exec: async () => undefined,
      prepare: () => ({ all: async () => ({ results: [] }) }),
    },
  } as TestCloudflareEnv,
};

const envProxy = new Proxy({} as TestCloudflareEnv, {
  get(_target, property) {
    return Reflect.get(cloudflareEnvStore.current, property);
  },
});

const globalEnvKey = "__upshotShareWorkerTestCloudflareEnv";
Reflect.set(globalThis, globalEnvKey, envProxy);

const srcRoot = resolve(fileURLToPath(new URL("..", import.meta.url)));

function resolveTypeScriptTarget(basePath: string): string | null {
  for (const candidate of [
    basePath,
    `${basePath}.ts`,
    `${basePath}.tsx`,
    resolve(basePath, "index.ts"),
    resolve(basePath, "index.tsx"),
  ]) {
    if (existsSync(candidate) && statSync(candidate).isFile()) {
      return pathToFileURL(candidate).href;
    }
  }
  return null;
}

registerHooks({
  resolve(specifier, context, nextResolve) {
    if (specifier === "cloudflare:workers") {
      return {
        shortCircuit: true,
        url: "upshot-test://cloudflare-workers",
      };
    }
    if (specifier.startsWith("@/")) {
      const target = resolveTypeScriptTarget(
        resolve(srcRoot, specifier.slice(2)),
      );
      if (target) return { shortCircuit: true, url: target };
    }
    if (
      (specifier.startsWith("./") || specifier.startsWith("../")) &&
      context.parentURL?.startsWith("file://")
    ) {
      const parentDir = resolve(fileURLToPath(context.parentURL), "..");
      const target = resolveTypeScriptTarget(resolve(parentDir, specifier));
      if (target) return { shortCircuit: true, url: target };
    }
    return nextResolve(specifier, context);
  },
  load(url, context, nextLoad) {
    if (url === "upshot-test://cloudflare-workers") {
      return {
        format: "module",
        shortCircuit: true,
        source: `export const env = globalThis.${globalEnvKey};`,
      };
    }
    return nextLoad(url, context);
  },
});

let moduleLoadCounter = 0;

async function loadFreshUploadsModule(): Promise<{
  ensureSchema: () => Promise<Array<string>>;
}> {
  moduleLoadCounter += 1;
  const moduleUrl = `${pathToFileURL(resolve(srcRoot, "lib/uploads.server.ts")).href}?case=${moduleLoadCounter}`;
  return (await import(moduleUrl)) as {
    ensureSchema: () => Promise<Array<string>>;
  };
}

interface SqliteHarnessOptions {
  onExec?: (sql: string, requestId: string | undefined) => Promise<void> | void;
  onPragmaAll?: (
    sql: string,
    requestId: string | undefined,
  ) => Promise<void> | void;
}

function createSqliteD1(
  sqlite: DatabaseSync,
  requestContext: AsyncLocalStorage<string>,
  options: SqliteHarnessOptions = {},
): { db: TestD1Database; queryLog: Array<{ requestId?: string; sql: string }> } {
  const queryLog: Array<{ requestId?: string; sql: string }> = [];
  const db: TestD1Database = {
    async exec(sql: string) {
      const requestId = requestContext.getStore();
      queryLog.push({ requestId, sql });
      if (options.onExec) {
        await options.onExec(sql, requestId);
      }
      sqlite.exec(sql);
    },
    prepare(sql: string) {
      return {
        async all<T>() {
          const requestId = requestContext.getStore();
          queryLog.push({ requestId, sql });
          if (options.onPragmaAll) {
            await options.onPragmaAll(sql, requestId);
          }
          const rows = sqlite.prepare(sql).all() as Array<T>;
          return { results: rows };
        },
      };
    },
  };
  return { db, queryLog };
}

function tableNames(sqlite: DatabaseSync): Set<string> {
  const rows = sqlite
    .prepare("SELECT name FROM sqlite_master WHERE type = 'table'")
    .all() as Array<{ name: string }>;
  return new Set(rows.map((row) => row.name));
}

function columnNames(sqlite: DatabaseSync, table: string): Set<string> {
  const rows = sqlite.prepare(`PRAGMA table_info(${table})`).all() as Array<{
    name: string;
  }>;
  return new Set(rows.map((row) => row.name));
}

test("ensureSchema isolates a cancelled request so a subsequent request succeeds without cross-request promise poisoning", async () => {
  const sqlite = new DatabaseSync(":memory:");
  const requestContext = new AsyncLocalStorage<string>();
  let releaseCancelledCheck: (() => void) | undefined;
  const firstRequestPaused = new Promise<void>((resolveReady) => {
    releaseCancelledCheck = resolveReady;
  });

  const { db } = createSqliteD1(sqlite, requestContext, {
    async onExec(_sql, requestId) {
      if (requestId === "cancelled-request") {
        releaseCancelledCheck?.();
        await new Promise<never>(() => {});
      }
    },
  });
  cloudflareEnvStore.current = { DB: db };

  const { ensureSchema } = await loadFreshUploadsModule();

  void requestContext.run("cancelled-request", () => ensureSchema());
  await firstRequestPaused;

  const secondResult = await Promise.race([
    requestContext.run("fresh-request", () => ensureSchema()),
    new Promise<never>((_resolve, reject) =>
      setTimeout(
        () =>
          reject(
            new Error(
              "Subsequent request hung waiting on cancelled request promise",
            ),
          ),
        500,
      ),
    ),
  ]);

  assert.ok(secondResult.includes("uploads.chapters"));
  assert.ok(secondResult.includes("uploads.summary"));
  assert.ok(secondResult.includes("uploads.audio_key"));
  assert.ok(secondResult.includes("comments.parent_id"));
  assert.ok(secondResult.includes("view_events.viewer_id"));

  const tables = tableNames(sqlite);
  for (const expectedTable of [
    "uploads",
    "comments",
    "likes",
    "reactions",
    "view_events",
    "attempts",
  ]) {
    assert.ok(tables.has(expectedTable), `Missing table ${expectedTable}`);
  }
  sqlite.close();
});

test("ensureSchema tolerates concurrent first requests racing on ALTER TABLE ADD COLUMN", async () => {
  const sqlite = new DatabaseSync(":memory:");
  sqlite.exec(
    "CREATE TABLE uploads (id TEXT PRIMARY KEY, filename TEXT NOT NULL, content_type TEXT NOT NULL, size INTEGER NOT NULL, width INTEGER, height INTEGER, r2_key TEXT NOT NULL, created_at TEXT NOT NULL DEFAULT (datetime('now')))",
  );
  sqlite.exec(
    "CREATE TABLE comments (id TEXT PRIMARY KEY, upload_id TEXT NOT NULL, viewer_id TEXT NOT NULL, author_name TEXT NOT NULL, text TEXT NOT NULL, timestamp REAL, created_at TEXT NOT NULL DEFAULT (datetime('now')))",
  );
  sqlite.exec(
    "CREATE TABLE view_events (id TEXT PRIMARY KEY, upload_id TEXT NOT NULL, country TEXT, city TEXT, referrer TEXT, device TEXT, created_at TEXT NOT NULL DEFAULT (datetime('now')))",
  );

  const requestContext = new AsyncLocalStorage<string>();
  let pragmaCount = 0;
  let releaseBarrier: (() => void) | undefined;
  const bothReadLegacyColumns = new Promise<void>((resolveBarrier, rejectBarrier) => {
    const timer = setTimeout(
      () =>
        rejectBarrier(
          new Error("Second concurrent request never reached PRAGMA table_info"),
        ),
      500,
    );
    releaseBarrier = () => {
      clearTimeout(timer);
      resolveBarrier();
    };
  });

  const { db } = createSqliteD1(sqlite, requestContext, {
    async onPragmaAll(sql) {
      if (sql === "PRAGMA table_info(uploads)" && pragmaCount < 2) {
        pragmaCount += 1;
        if (pragmaCount === 2) releaseBarrier?.();
        await bothReadLegacyColumns;
      }
    },
  });
  cloudflareEnvStore.current = { DB: db };

  const { ensureSchema } = await loadFreshUploadsModule();

  const [firstApplied, secondApplied] = await Promise.all([
    requestContext.run("concurrent-1", () => ensureSchema()),
    requestContext.run("concurrent-2", () => ensureSchema()),
  ]);

  const combined = new Set([...firstApplied, ...secondApplied]);
  assert.ok(combined.has("uploads.chapters"));
  assert.ok(combined.has("uploads.audio_key"));
  assert.ok(combined.has("comments.media_duration"));
  assert.ok(combined.has("view_events.furthest"));

  const uploadColumns = columnNames(sqlite, "uploads");
  for (const col of [
    "media_type",
    "duration",
    "title",
    "poster_key",
    "transcript_key",
    "storyboard_key",
    "storyboard_meta",
    "chapters",
    "summary",
    "views",
    "social_enabled",
    "access",
    "password_hash",
    "settings",
    "audio_key",
  ]) {
    assert.ok(uploadColumns.has(col), `Missing uploads column ${col}`);
  }
  sqlite.close();
});

test("ensureSchema skips redundant DDL after completion and propagates real migration errors until recovery", async () => {
  const sqlite = new DatabaseSync(":memory:");
  const requestContext = new AsyncLocalStorage<string>();
  let shouldFailAlter = true;

  const { db, queryLog } = createSqliteD1(sqlite, requestContext, {
    async onExec(sql) {
      if (shouldFailAlter && sql.startsWith("ALTER TABLE uploads ADD COLUMN title")) {
        throw new Error("Simulated transient D1 failure");
      }
    },
  });
  cloudflareEnvStore.current = { DB: db };

  const { ensureSchema } = await loadFreshUploadsModule();

  await assert.rejects(
    () => requestContext.run("failing-request", () => ensureSchema()),
    /Simulated transient D1 failure/,
  );
  assert.equal(columnNames(sqlite, "uploads").has("title"), false);

  shouldFailAlter = false;
  const recoveredApplied = await requestContext.run("recovery-request", () =>
    ensureSchema(),
  );
  assert.ok(recoveredApplied.includes("uploads.title"));

  const queriesBeforeRepeat = queryLog.length;
  const repeatApplied = await requestContext.run("steady-state-request", () =>
    ensureSchema(),
  );
  assert.deepEqual(repeatApplied, []);
  assert.equal(queryLog.length, queriesBeforeRepeat);
  sqlite.close();
});
