import { existsSync, readFileSync } from "node:fs"
import { resolve } from "node:path"
import { bindings, defineConfig } from "cf/config"

type Deployment = {
  workerName: string
  databaseName?: string
  databaseId: string
  bucketName: string
}

const deploymentFile = resolve(process.cwd(), "upshot.deploy.json")

const localDefaults: Deployment = {
  workerName: "upshot",
  databaseName: "upshot-db",
  databaseId: "6a1f0c2e-8d3b-4f7a-9e5c-2b4d6f8a0c13",
  bucketName: "upshot-files",
}

const deployment: Deployment = existsSync(deploymentFile)
  ? { ...localDefaults, ...JSON.parse(readFileSync(deploymentFile, "utf8")) }
  : localDefaults

const optionalSecrets = [
  "AUTHOR_NAME",
  "AUTHOR_AVATAR",
  "AUTH_SECRET",
  "GITHUB_CLIENT_ID",
  "GITHUB_CLIENT_SECRET",
  "GOOGLE_CLIENT_ID",
  "GOOGLE_CLIENT_SECRET",
]

/**
 * The dev server passes only declared secrets to the Worker, so declare the
 * optional ones that .dev.vars sets. A deployment never declares them,
 * because a declared secret must exist before `cf deploy` succeeds.
 */
function localSecrets() {
  const file = resolve(process.cwd(), ".dev.vars")
  const lines = existsSync(file) ? readFileSync(file, "utf8").split("\n") : []
  return Object.fromEntries(
    optionalSecrets
      .filter((name) => lines.some((line) => new RegExp(`^${name}=.`).test(line)))
      .map((name) => [name, bindings.secret()]),
  )
}

export default defineConfig(({ mode }) => ({
  worker: {
    name: deployment.workerName,
    compatibilityDate: "2026-07-17",
    compatibilityFlags: ["nodejs_compat"],
    entrypoint: "@tanstack/react-start/server-entry",
    observability: {
      enabled: true,
    },
    env: {
      /** Upload metadata, comments, likes and views. The worker creates its own tables. */
      DB: bindings.d1({ name: deployment.databaseName, id: deployment.databaseId }),
      /** Screenshots, recordings, posters, transcripts and storyboards. */
      BUCKET: bindings.r2({ name: deployment.bucketName }),
      UPLOAD_TOKEN: bindings.secret(),
      ...(mode === "development" ? localSecrets() : {}),
    },
  },
}))
