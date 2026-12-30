# Upshot Share Worker

The Cloudflare Worker that stores and shares Upshot screenshots and recordings. Each person deploys a copy to their own Cloudflare account. Every screenshot and recording gets a share page. The owner sets who can open the page, edits its text, and sees how it was watched.

Built with [TanStack Start](https://tanstack.com/start/latest) on [Cloudflare Workers](https://developers.cloudflare.com/workers/), with [Kobra](https://kobra.systems/) components for the interface, [R2](https://developers.cloudflare.com/r2/) for file storage, and [D1](https://developers.cloudflare.com/d1/) for metadata.

`provenance.yaml` names the source repository and commit this folder was copied from.

## Set Up

Requirements: Git, Node.js 22.23 or newer in version 22, 24.22 or newer in version 24, or 26.12 or newer, [pnpm](https://pnpm.io/installation), and a Cloudflare account. The interface components in `src/kobra` come from a private repository, [upshot_kobra_components](https://github.com/chriswinsatlife/upshot_kobra_components), because [Kobra](https://kobra.systems/) is a paid library. The Worker builds only with access to that repository.

- Download the code and install its packages:

  ```bash
  git clone --depth 1 --recurse-submodules https://github.com/chriswinsatlife/upshot.git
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
git pull --recurse-submodules
git submodule update --init
pnpm install
pnpm run deploy
```

The token stays the same.

## How it works

1. The Upshot macOS app captures a screenshot or screen recording
2. The file is uploaded to this worker (either via multipart form or streaming upload)
3. For recordings, the app then sends sidecar assets in the background: a poster frame, a title, the on-device transcript, a scrub-preview sprite sheet, the sound as M4A, and a summary when a summary provider is set up in the app
4. The worker stores files in R2 and metadata in D1
5. A shareable link is returned (e.g. `https://your-worker.workers.dev/k3v9x0q7m2t8b5zd`)

### Share page

A recording's page has:

- A video player with chapters, frame previews while seeking, captions, playback speed, and a miniplayer
- A timeline under the player: a strip of frames with markers for comments and reactions. Clicking a frame or a marker seeks the video. A recording without frame previews shows the markers above the progress bar instead
- A sidebar with Comments, Summary, and Transcript. The sidebar can be hidden
- Emoji reactions, and comments pinned to a moment, with replies. C starts a comment. A comment can also be a voice, camera, or screen recording made on the page
- A transcript that follows playback, seeks when a line is clicked, and can be searched and copied
- A Share menu that copies the link, a link that starts at the current time, or the code to embed the player on another site

A screenshot's page shows the image with comments, likes, and Copy image.

The Download menu offers the video, the sound (M4A), captions (VTT), subtitles (SRT), the transcript (TXT), or a ZIP file with all of them plus the summary. Only files that exist are listed.

Every page follows the system's light or dark appearance. The More menu (•••) switches between them for every viewer, signed in or not. The browser remembers a choice that differs from the system. Every page tells search engines to skip it. Links unfurl with a title and an image in chat apps, unless the page needs a password or is private.

### Privacy

The owner sets who can open each page under Access. A new upload starts as Anyone with the link.

| Access | Who can open the page and its files |
| ------ | ----------------------------------- |
| Anyone with the link | Everybody who has the link |
| Password | Viewers who type the password. Changing the password signs out everybody who used the old one |
| Private | Only the owner |

The setting covers the page, the embedded player, the video, and every download. Links use 16 random characters; links from older versions keep working.

### Owner tools

To manage a page, open it, choose Manage as the owner in the More menu (•••), and paste the upload token. The browser stays signed in for 90 days. The owner can then:

- Rename the page and edit its summary and transcript
- Change who can open the page
- Turn comments, reactions, guests, the summary, chapters, the transcript, and downloads on or off, and set the starting playback speed
- See who viewed the page. Viewers who signed in or typed a name with a comment are listed by name; others are listed as Anonymous with a device, a country, and how far they got
- See average time watched, how many viewers finished, where viewers stopped, and their countries, sources, and devices. The owner's own visits are not counted
- Delete the page and everything stored for it

An upload can start with comments, likes, and reactions turned off (the Upshot app asks before sharing).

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
| `POST`   | `/api/assets/:id`         | Bearer | Attach sidecars to an upload: poster, audio, transcript, storyboard, title, summary, chapters |
| `DELETE` | `/api/upload/:id`         | Bearer | Delete an upload permanently: R2 files, comments, likes, reactions, view events |
| `PATCH`  | `/api/shares/:id`         | Owner  | Change the title, summary, chapters, transcript lines, access, password, or settings |
| `DELETE` | `/api/shares/:id`         | Owner  | Delete an upload permanently, the same as `DELETE /api/upload/:id` |
| `GET`    | `/api/insights/:id`       | Owner  | Viewers, time watched, retention, countries, sources, devices      |
| `POST`   | `/api/owner`              | Bearer or token | Sign in as the owner with JSON `{ token }`. With the Bearer token and `?next=/:id`, returns a sign-in address that works for two minutes |
| `DELETE` | `/api/owner`              | Public | Sign out as the owner                                              |
| `POST`   | `/api/unlock/:id`         | Public | Open a page that needs a password with JSON `{ password }`         |
| `GET`    | `/api/media/:id`          | Viewer | Serve raw file from R2 (Range requests supported)                  |
| `GET`    | `/api/download/:id/:kind` | Viewer | Download `original`, `audio`, `vtt`, `srt`, `txt`, `summary`, or `zip` |
| `GET`    | `/api/image/:id`          | Viewer | Serve a screenshot from R2                                         |
| `GET`    | `/api/poster/:id`         | Viewer | Poster frame for a recording                                       |
| `GET`    | `/api/captions/:id`       | Viewer | Captions as WebVTT, generated from the stored transcript           |
| `GET`    | `/api/storyboard/:id`     | Viewer | Scrub-preview sprite sheet                                         |
| `GET`    | `/api/storyboard-vtt/:id` | Viewer | Thumbnails WebVTT pointing at sprite tiles                         |
| `GET`    | `/api/comments/:id`       | Viewer | List comments for an upload (403 if the upload has comments off)   |
| `POST`   | `/api/comments/:id`       | Viewer | Post a comment or a reply. Send a form with `file` and `comment` for a recording |
| `PATCH`  | `/api/comments/:id`       | Viewer | Edit a comment (author only)                                       |
| `DELETE` | `/api/comments/:id`       | Viewer | Delete a comment (author or owner)                                 |
| `GET`    | `/api/comment-media/:id/:commentId` | Viewer | Play a recorded comment                                  |
| `GET`    | `/api/likes/:id`          | Viewer | Like count, and whether this viewer already liked                  |
| `POST`   | `/api/likes/:id`          | Viewer | Like an upload                                                     |
| `DELETE` | `/api/likes/:id`          | Viewer | Unlike an upload                                                   |
| `GET`    | `/api/reactions/:id`      | Viewer | List emoji reactions for a recording (403 if the upload has reactions off) |
| `POST`   | `/api/reactions/:id`      | Viewer | Add a reaction with JSON `{ emoji, timestamp }`                    |
| `DELETE` | `/api/reactions/:id`      | Viewer | Delete a reaction with JSON `{ reactionId }` (author or owner)     |
| `GET`    | `/api/auth/me`            | Public | Session probe: configured providers + signed-in user               |
| `GET`    | `/api/auth/login`         | Public | Start OAuth sign-in (`?provider=github\|google&redirect=/:id`)     |
| `GET`    | `/api/auth/callback/:provider` | Public | OAuth callback (register this URL on your OAuth app)          |
| `POST`   | `/api/auth/logout`        | Public | Clear the session cookie                                           |
| `POST`   | `/api/view/:id`           | Viewer | Record a visit and return its ID                                   |
| `PATCH`  | `/api/view/:id`           | Viewer | Record how much of the video a visit watched                       |
| `GET`    | `/:id`                    | Viewer | Share page with OG tags. `?t=90` starts a recording at 1:30        |
| `GET`    | `/embed/:id`              | Viewer | The player alone, for an iframe on another site                    |

Viewer means anybody the upload's access setting lets in. Owner means the Bearer token or an owner sign-in on the page.

### Multipart Upload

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

### Streaming Upload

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
  "id": "k3v9x0q7m2t8b5zd",
  "url": "https://your-worker.workers.dev/k3v9x0q7m2t8b5zd",
  "filename": "screenshot.png",
  "size": 204800
}
```

### Sidecar assets

After a video upload, the Upshot app enriches the share page with a second, best-effort request. Every part is optional — the page works without them and upgrades as they land.

```bash
curl -X POST https://your-worker.workers.dev/api/assets/k3v9x0q7m2t8b5zd \
  -H "Authorization: Bearer YOUR_TOKEN" \
  -F "poster=@poster.jpg;type=image/jpeg" \
  -F "audio=@sound.m4a;type=audio/mp4" \
  -F "title=Onboarding walkthrough" \
  -F "summary=Installs the app and records one window." \
  -F 'chapters=[{"title":"Installing","start":0},{"title":"Recording a window","start":140}]' \
  -F "transcript=@transcript.json" \
  -F "storyboard=@storyboard.jpg;type=image/jpeg" \
  -F 'storyboard_meta={"tileWidth":160,"tileHeight":104,"columns":6,"interval":2,"count":37}'
```

- `transcript` is JSON: `{ "cues": [{ "start", "end", "text" }], "words": [{ "text", "start", "end" }] }`. Cues drive the captions and transcript panel; word timings are optional.
- `summary` is plain text, stored up to 2,000 characters. `chapters` is a JSON array of `{ title, start }`, with `start` in seconds. The Upshot app sends `summary` in a separate request after the other sidecars, and does not send `chapters` yet.
- `storyboard` is a sprite-sheet JPEG; `storyboard_meta` describes its grid. The worker generates the thumbnails WebVTT from it at request time.

## Configuration

### Secrets

`pnpm run deploy` sets `UPLOAD_TOKEN`. Set the others with `pnpm exec cf workers secrets update <NAME> --worker <worker-name> --text '<value>'` (the worker name is in `upshot.deploy.json`):

| Secret          | Description                                                         | Required |
| --------------- | ------------------------------------------------------------------- | -------- |
| `UPLOAD_TOKEN`  | Shared token for authenticating uploads (generated by `pnpm run deploy`) | Yes      |
| `AUTHOR_NAME`   | Name on the owner's comments and in link previews                   | No       |
| `AUTHOR_AVATAR` | Avatar URL shown beside the owner's comments (initials when unset)| No       |
| `GITHUB_CLIENT_ID` / `GITHUB_CLIENT_SECRET` | GitHub OAuth app credentials — enables "Sign in with GitHub" for comments | No |
| `GOOGLE_CLIENT_ID` / `GOOGLE_CLIENT_SECRET` | Google OAuth client credentials — enables "Sign in with Google" for comments | No |
| `AUTH_SECRET`   | Overrides the session-cookie signing key (defaults to `UPLOAD_TOKEN`) | No     |

### Comment sign-in

Without a sign-in provider, viewers comment and react as guests: a guest types a name with the first comment, and the browser remembers that guest for a year. With GitHub or Google sign-in configured, viewers sign in, and comments carry the account's name and avatar. The owner can turn guests on or off for each page under Settings.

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

Configure one provider or both — only configured providers show up as sign-in buttons.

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
git submodule update --init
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
