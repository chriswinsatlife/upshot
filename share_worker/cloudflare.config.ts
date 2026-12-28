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

export default defineConfig({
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
    },
  },
})
