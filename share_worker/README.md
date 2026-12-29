# Upshot Share Worker

The Cloudflare Worker that stores and shares Upshot screenshots and recordings. Each person deploys a copy to their own Cloudflare account. Screenshots get a viewer page, and recordings get a page with a video player and transcript.

Built with [TanStack Start](https://tanstack.com/start/latest) on [Cloudflare Workers](https://developers.cloudflare.com/workers/), with [Kumo](https://kumo-ui.com/) for the UI, [Video.js v10](https://videojs.org/) for the player, [R2](https://developers.cloudflare.com/r2/) for file storage, and [D1](https://developers.cloudflare.com/d1/) for metadata.

`provenance.yaml` names the source repository and commit this folder was copied from.

## Set Up

Requirements: Git, Node.js 22.23 or newer in version 22, 24.22 or newer in version 24, or 26.12 or newer, [pnpm](https://pnpm.io/installation), and a Cloudflare account.

- Download the code and install its packages:

  ```bash
  git clone --depth 1 https://github.com/chriswinsatlife/upshot.git
  cd upshot/share_worker
  pnpm install
  ```

- Sign in to Cloudflare. The command opens a browser:

  ```bash
  pnpm exec cf auth login
  ```

- Deploy the Worker:

  ```bash
  pnpm run deploy
  ```

- In Upshot, open Settings, Cloud. Paste the Worker URL and token that the deploy command prints, then click Verify.

The deploy command creates the D1 database and R2 bucket, sets a random `UPLOAD_TOKEN`, and writes the resource names and IDs to `upshot.deploy.json`. Keep that file, because later deploys read it. The token is printed once and is not saved in any file. Upshot keeps the token in the Keychain. The Worker creates its database tables when Upshot verifies the connection.

Use `pnpm run deploy`. `pnpm deploy` is a different, built-in pnpm command.

### Deploy Options

- `pnpm run deploy -- --account <id>`: choose the Cloudflare account when the sign-in has several.
- `pnpm run deploy -- --name <worker-name>`: name the Worker on the first deploy. The default is `upshot`.
- `pnpm run deploy -- --adopt <worker URL or name>`: on the first deploy, replace the code of an existing Upshot or Upshot Worker and keep its database, bucket, links, and token.
- `pnpm run deploy -- --rotate-token`: replace the token. Paste the new token into Upshot.
- `pnpm run deploy -- --force`: deploy over changes made in the Cloudflare dashboard.

A Worker made with the former Deploy to Cloudflare button is also connected to Workers Builds, which can redeploy the old code. After `--adopt`, open the Worker in the Cloudflare dashboard and choose Settings, Build, Disconnect.

## Update

Upshot compares the deployed version with [`version.json`](version.json) and shows a notice in Settings, Cloud when a newer version exists. Run these commands in `share_worker`:

```bash
git pull
pnpm install
pnpm run deploy
```

The token stays the same.

## How it works

1. The Upshot macOS app captures a screenshot or screen recording
2. The file is uploaded to this worker (either via multipart form or streaming upload)
3. For recordings, the app then sends sidecar assets in the background: a poster frame, a title, the on-device transcript, and a scrub-preview sprite sheet
4. The worker stores files in R2 and metadata in D1
5. A shareable link is returned (e.g. `https://your-worker.workers.dev/a1b2c3d4`)

Anyone with a recording link sees a share page with:

- A video player with hover scrub previews, captions, playback speed, and a floating player window
- A live transcript panel — the active line follows playback, clicking a line seeks, search filters with highlighting
- A Summary tab with the recording's summary and chapters, when the upload has them. Clicking a chapter seeks the video
- Comments and emoji reactions pinned to a moment in the video. Both require signing in with GitHub or Google (see [Comment sign-in](#comment-sign-in-required-oauth) below); an upload can also turn both off entirely
- Markers on the player timeline for chapters, comments, and reactions
- View counts, and OG tags so links unfurl with a poster image in chat apps

Screenshots keep a lightweight viewer page with download, copy link, and copy image actions, plus comments and likes. The transcript is rendered server-side, so share pages arrive readable and indexable.

Each upload picks its own title and whether comments/likes are enabled at upload time (the Upshot app prompts for this before sharing); both default to on if the client doesn't specify.

## API

All API routes are CORS-enabled. Routes marked with a lock require a Bearer token (`UPLOAD_TOKEN`).

| Method   | Route                     | Auth   | Description                                                        |
| -------- | ------------------------- | ------ | ------------------------------------------------------------------ |
| `GET`    | `/api/version`            | Public | Returns the deployed worker version                                |
| `POST`   | `/api/setup`              | Bearer | Idempotently provision the D1 schema                               |
| `GET`    | `/api/ping`               | Bearer | Connection health check (returns `version`)                        |
| `POST`   | `/api/upload`             | Bearer | Multipart file upload                                              |
| `PUT`    | `/api/upload`             | Bearer | Streaming upload (raw bytes, metadata via headers)                 |
| `POST`   | `/api/upload/multipart`   | Bearer | Start an R2 multipart upload using the same metadata headers        |
| `PUT`    | `/api/upload/multipart/:id` | Bearer | Upload a part; query: `key`, `uploadId`, `partNumber`              |
| `POST`   | `/api/upload/multipart/:id` | Bearer | Complete with JSON `{ key, uploadId, parts: [{ partNumber, etag }] }` |
| `DELETE` | `/api/upload/multipart/:id` | Bearer | Abort unfinished parts; query: `key`, `uploadId`                  |
| `POST`   | `/api/register`           | Bearer | Register metadata for a file already uploaded to R2                |
| `POST`   | `/api/assets/:id`         | Bearer | Attach sidecars to an upload: poster, transcript, storyboard, title, summary, chapters |
| `DELETE` | `/api/upload/:id`         | Bearer | Delete an upload permanently: R2 files, comments, likes, reactions, view events |
| `GET`    | `/api/media/:id`          | Public | Serve raw file from R2 (Range requests supported)                  |
| `GET`    | `/api/image/:id`          | Public | Serve a screenshot from R2                                         |
| `GET`    | `/api/poster/:id`         | Public | Poster frame for a recording                                       |
| `GET`    | `/api/captions/:id`       | Public | Captions as WebVTT, generated from the stored transcript           |
| `GET`    | `/api/storyboard/:id`     | Public | Scrub-preview sprite sheet                                         |
| `GET`    | `/api/storyboard-vtt/:id` | Public | Thumbnails WebVTT pointing at sprite tiles                         |
| `GET`    | `/api/comments/:id`       | Public | List comments for an upload (403 if the upload has comments off)   |
| `POST`   | `/api/comments/:id`       | Public | Post a comment — requires a signed-in session (401 otherwise)      |
| `PATCH`  | `/api/comments/:id`       | Public | Edit a comment (author only, signed in)                            |
| `DELETE` | `/api/comments/:id`       | Public | Delete a comment (author only, signed in)                          |
| `GET`    | `/api/likes/:id`          | Public | Like count, and whether the signed-in viewer already liked          |
| `POST`   | `/api/likes/:id`          | Public | Like an upload — requires a signed-in session (401 otherwise)      |
| `DELETE` | `/api/likes/:id`          | Public | Unlike an upload (signed in)                                       |
| `GET`    | `/api/reactions/:id`      | Public | List emoji reactions for a recording (403 if the upload has comments off) |
| `POST`   | `/api/reactions/:id`      | Public | Add a reaction with JSON `{ emoji, timestamp }` — requires a signed-in session |
| `DELETE` | `/api/reactions/:id`      | Public | Delete a reaction with JSON `{ reactionId }` (author only, signed in) |
| `GET`    | `/api/auth/me`            | Public | Session probe: configured providers + signed-in user               |
| `GET`    | `/api/auth/login`         | Public | Start OAuth sign-in (`?provider=github\|google&redirect=/:id`)     |
| `GET`    | `/api/auth/callback/:provider` | Public | OAuth callback (register this URL on your OAuth app)          |
| `POST`   | `/api/auth/logout`        | Public | Clear the session cookie                                           |
| `POST`   | `/api/view/:id`           | Public | Increment the view counter (client-deduplicated)                   |
| `GET`    | `/:id`                    | Public | Share page (recordings) or viewer page (screenshots) with OG tags  |

### Upload (multipart)

```bash
curl -X POST https://your-worker.workers.dev/api/upload \
  -H "Authorization: Bearer YOUR_TOKEN" \
  -F "file=@screenshot.png" \
  -F "width=1920" \
  -F "height=1080" \
  -F "title=Onboarding walkthrough" \
  -F "social_enabled=false"
```

`title` and `social_enabled` are both optional. `social_enabled` defaults to `true`; pass `false` (or `0`) to turn off comments, likes, and reactions for this upload.

### Upload (streaming)

For large files. The request body is the raw file — no buffering in Worker memory.

```bash
curl -X PUT https://your-worker.workers.dev/api/upload \
  -H "Authorization: Bearer YOUR_TOKEN" \
  -H "Content-Type: image/png" \
  -H "X-Filename: screenshot.png" \
  -H "X-Width: 1920" \
  -H "X-Height: 1080" \
  -H "X-Title: Onboarding walkthrough" \
  -H "X-Social-Enabled: false" \
  --data-binary @screenshot.png
```

`X-Title` and `X-Social-Enabled` are both optional, with the same defaults as the multipart form above.

For large recordings, start a multipart upload to receive `{ id, key, uploadId }`, send consecutive 16 MiB parts, then complete to receive the usual share URL. The last part may be smaller. Metadata is saved at initiation; the share is created only after R2 has assembled the file. Completion can be repeated after a lost response. Existing single-request uploads continue to work, so deploy the Worker update before the app update.

### Response

```json
{
  "id": "a1b2c3d4",
  "url": "https://your-worker.workers.dev/a1b2c3d4",
  "filename": "screenshot.png",
  "size": 204800
}
```

### Sidecar assets

After a video upload, the Upshot app enriches the share page with a second, best-effort request. Every part is optional — the page works without them and upgrades as they land.

```bash
curl -X POST https://your-worker.workers.dev/api/assets/a1b2c3d4 \
  -H "Authorization: Bearer YOUR_TOKEN" \
  -F "poster=@poster.jpg;type=image/jpeg" \
  -F "title=Onboarding walkthrough" \
  -F "summary=Installs the app and records one window." \
  -F 'chapters=[{"title":"Installing","start":0},{"title":"Recording a window","start":140}]' \
  -F "transcript=@transcript.json" \
  -F "storyboard=@storyboard.jpg;type=image/jpeg" \
  -F 'storyboard_meta={"tileWidth":160,"tileHeight":104,"columns":6,"interval":2,"count":37}'
```

- `transcript` is JSON: `{ "cues": [{ "start", "end", "text" }], "words": [{ "text", "start", "end" }] }`. Cues drive the captions and transcript panel; word timings are optional.
- `summary` is plain text, stored up to 2,000 characters. `chapters` is a JSON array of `{ title, start }`, with `start` in seconds. The Upshot app does not send either one yet.
- `storyboard` is a sprite-sheet JPEG; `storyboard_meta` describes its grid. The worker generates the thumbnails WebVTT from it at request time.

## Configuration

### Secrets

`pnpm run deploy` sets `UPLOAD_TOKEN`. Set the others with `pnpm exec cf workers secrets update <NAME> --worker <worker-name> --text '<value>'` (the worker name is in `upshot.deploy.json`):

| Secret          | Description                                                         | Required |
| --------------- | ------------------------------------------------------------------- | -------- |
| `UPLOAD_TOKEN`  | Shared token for authenticating uploads (generated by `pnpm run deploy`) | Yes      |
| `AUTHOR_NAME`   | Display name shown on shared pages (hidden when unset)              | No       |
| `AUTHOR_AVATAR` | Avatar URL shown beside the name on shared pages (hidden when unset)| No       |
| `GITHUB_CLIENT_ID` / `GITHUB_CLIENT_SECRET` | GitHub OAuth app credentials — enables "Sign in with GitHub" for comments | No |
| `GOOGLE_CLIENT_ID` / `GOOGLE_CLIENT_SECRET` | Google OAuth client credentials — enables "Sign in with Google" for comments | No |
| `AUTH_SECRET`   | Overrides the session-cookie signing key (defaults to `UPLOAD_TOKEN`) | No     |

### Comment sign-in (required OAuth)

Comments, likes, and reactions always require a signed-in viewer — there is no anonymous/guest path. Configure GitHub and/or Google OAuth to turn the features on; without at least one provider configured, the comment box and like button simply don't appear on share pages, since there'd be no way to sign in. Comments carry the signed-in account's name and avatar.

There is no central auth service: you register your own OAuth app, and viewers sign in against your deployment only. Sessions are stateless HMAC-signed cookies — no extra tables, nothing to manage.

Deploy first, then create the OAuth app (the callback URL needs your worker's URL):

**GitHub** (~2 minutes): [github.com/settings/developers](https://github.com/settings/developers) → New OAuth App → set the authorization callback URL to `https://<your-worker>/api/auth/callback/github`. Only the public profile (id, username, avatar) is requested.

**Google**: [console.cloud.google.com/apis/credentials](https://console.cloud.google.com/apis/credentials) → Create OAuth client ID (Web application) → add `https://<your-worker>/api/auth/callback/google` as an authorized redirect URI. You'll need to configure the consent screen first; only the `openid profile` scope is requested, so no verification is required. Publish the consent screen (Audience → In production), otherwise only test users can sign in.

Then set the secrets:

```bash
pnpm exec cf workers secrets update GITHUB_CLIENT_ID --worker <worker-name> --text '<value>'
pnpm exec cf workers secrets update GITHUB_CLIENT_SECRET --worker <worker-name> --text '<value>'
pnpm exec cf workers secrets update GOOGLE_CLIENT_ID --worker <worker-name> --text '<value>'
pnpm exec cf workers secrets update GOOGLE_CLIENT_SECRET --worker <worker-name> --text '<value>'
```

Configure one provider or both — only configured providers show up as sign-in buttons. Removing both secrets turns off comments and likes entirely (no anonymous fallback).

### Bindings

Declared in [`cloudflare.config.ts`](cloudflare.config.ts), which reads your
names and IDs from `upshot.deploy.json`:

| Type   | Binding        | Purpose                                     |
| ------ | -------------- | ------------------------------------------- |
| R2     | `BUCKET`       | File storage for screenshots and recordings |
| D1     | `DB`           | SQLite database for upload metadata         |
| Secret | `UPLOAD_TOKEN` | The token Upshot sends                  |

## Development

```bash
pnpm install
cp .dev.vars.example .dev.vars   # set UPLOAD_TOKEN to anything for local use
pnpm run dev
```

This starts a local dev server at `http://localhost:3000` with hot reload,
running on workerd through the [`cf` CLI](https://developers.cloudflare.com/cf/).
Local R2 and D1 are simulated under `.cloudflare/state/` and persist between
runs. Point Upshot's Worker URL at `http://localhost:3000` to test uploads.

`pnpm typecheck` regenerates the binding types from `cloudflare.config.ts` and
runs `tsc`.

## License

MIT
