# Dhamma Echo YouTube Uploader

Programmatic, idempotent YouTube Data API v3 uploader for the **Dhamma Echo** Brand Account channel (**@DhammaEchoApp**, owned by `aungmyokyaw.dev@gmail.com`), fed strictly read-only from `Resources/dhamma.db`.

> **Rights & privacy note:** Uploads default to `private`, and bulk or public uploads are gated. See [`../../DATA_LICENSE.md`](../../DATA_LICENSE.md) before publishing recordings publicly.

## 1. Catalogue Database Schema (`Resources/dhamma.db`)

The bundled SQLite catalogue is strictly read-only (27.7 MB, 47,960 items total).

| Table | Rows | Key Columns | Notes |
| --- | ---: | --- | --- |
| `categories` | 8 | `id`, `name`, `type`, `language`, `source_url` | `audio`, `video`, `ebook`, `abhidhamma` in Myanmar/English |
| `teachers` | 256 | `id`, `name`, `name_myanmar`, `title`, `description`, `page_url`, `image_url` | **Only `name` is populated**; `name_myanmar`, `title`, `description`, `image_url` are empty/NULL across all 256 rows |
| `media` | 47,960 | `id`, `title`, `title_myanmar`, `type`, `format`, `language`, `url`, `file_size`, `duration`, `description`, `date_recorded`, `location`, `teacher_id`, `category_id`, `source_page` | `teacher_id` is populated for all 47,960 rows; `title_myanmar`, `description`, `file_size`, `duration`, `date_recorded`, and `location` are empty/NULL |
| `collections` | 1,315 | `id`, `name`, `description`, `teacher_id`, `type`, `source_page` | Series/disc groupings: `audio` (429), `video` (880), `ebook` (6) |
| `media_collections` | 19,657 | `media_id`, `collection_id`, `track_number` | Links **11,093** of the 29,070 MP3 audio talks to series playlists |

### Media Breakdown

| Category | Count | Uploader Scope |
| --- | ---: | --- |
| MP3 audio (Myanmar) | 28,806 | Included (108 distinct teachers) |
| MP3 audio (English) | 264 | Included |
| WMA audio | 1,493 | Excluded by default |
| MP4 video | 14,474 | Excluded by default |
| WMV/MPG video | 391 | Excluded by default |
| PDF eBook | 2,486 | Excluded by default |
| DOC/DOCX eBook | 46 | Excluded by default |

Featured teachers order (mirrors `FeaturedTeachers.orderedIDs` in `Packages/DhammaCore/Sources/DhammaCore/Models/CatalogueModels.swift`): `[16, 42, 40, 53, 61, 8, 55, 1307, 43]`.

### Where Audio, Artwork, and Metadata Live

Audio streams over HTTPS from `media.url` on allowlisted hosts (`dhammadownload.com`, `www.dhammadownload.com`, `www.abhidhammafoundation.org`). HTTP links upgrade to HTTPS; `file://` (16 rows) and `mms://` (1 row) are skipped, matching `MediaURLResolver.swift`.

Video artwork uses `../dhamma-echo/icons/app-icon.png` (1024x1024) when present, falling back to the concentric gold-ring emblem built from `Resources/AppIcon.icon/Assets/*.svg`. Teacher portraits come from `Resources/Teachers/<teacher_id>.jpg` (202 local files). Metadata comes from `media.title`, `teachers.name`, `media.language`, `collections.name`, and `media.source_page` / `media.url`.

## 2. GCP Project & OAuth Setup

Dedicated GCP project `dhamma-echo-youtube` (project number `951432955404`) has `youtube.googleapis.com` enabled.

### One-time Google Cloud Console step (manual)
OAuth consent screen and Desktop OAuth client creation require the web console:

1. Open **APIs & Services → OAuth consent screen** for project `dhamma-echo-youtube`:
   https://console.cloud.google.com/apis/credentials/consent?project=dhamma-echo-youtube
   - Choose **External** (or Internal if Workspace)
   - App name: `Dhamma Echo YouTube Uploader`
   - User support email & developer email: `aungmyokyaw.dev@gmail.com`
   - Add scopes: `.../auth/youtube.upload` and `.../auth/youtube`
   - Add test user: `aungmyokyaw.dev@gmail.com` (required while app status is *Testing*)
2. Open **APIs & Services → Credentials → Create Credentials → OAuth client ID**:
   https://console.cloud.google.com/apis/credentials?project=dhamma-echo-youtube
   - Application type: **Desktop app**
   - Name: `dhamma-echo-uploader-cli`
   - Download the JSON file and save it **outside the repo** at:
     ```sh
     ~/my-home/.private/dhamma-echo-youtube/client_secrets.json
     chmod 600 ~/my-home/.private/dhamma-echo-youtube/client_secrets.json
     ```
3. **Never** commit, print, or log `client_secrets.json` or `token.json`. Both live under `~/my-home/.private/dhamma-echo-youtube/` (gitignored), and `token.json` is written with `0600` permissions on first login.
4. On the first live run, a browser window opens — select **aungmyokyaw.dev@gmail.com** and then choose the **Dhamma Echo (@DhammaEchoApp)** Brand Account channel when prompted.

## 3. Environment Setup

Requires `ffmpeg`, `ffprobe`, and Python 3.10+ (using `uv`):

```sh
uv venv --python 3.12 scripts/youtube/.venv
uv pip install --python scripts/youtube/.venv/bin/python -r scripts/youtube/requirements.txt
```

## 4. Usage

### Dry-run preview (no API calls, no downloads)
```sh
scripts/youtube/.venv/bin/python scripts/youtube/uploader.py --dry-run --limit 6
```

Preview a single specific talk:
```sh
scripts/youtube/.venv/bin/python scripts/youtube/uploader.py --dry-run --media-id 2576
```

### Local render test (downloads MP3 + builds 1280×720 MP4, no upload)
```sh
scripts/youtube/.venv/bin/python scripts/youtube/uploader.py --render-only --media-id 2576 --max-duration-seconds 15
```

### Upload ONE private test video (acceptance step)
```sh
scripts/youtube/.venv/bin/python scripts/youtube/uploader.py --media-id 2576 --limit 1 --privacy private
```

After running, verify the video appears as **Private** in **YouTube Studio** under the **Dhamma Echo (@DhammaEchoApp)** channel, along with its teacher playlist and (if applicable) series playlist.

### Routine batch run (respects 10,000 units/day quota)
```sh
scripts/youtube/.venv/bin/python scripts/youtube/uploader.py --limit 6 --privacy private
```

## 5. Quota & Idempotency

| Operation | Quota Cost |
| --- | ---: |
| `videos.insert` | 1,600 units |
| `playlists.insert` | 50 units |
| `playlistItems.insert` | 50 units |

- Default daily quota budget: **10,000 units/day** (resets midnight Pacific Time). At 1,600 units per video, up to **6 uploads/day** fit comfortably (leave headroom for playlist calls).
- Sidecar state file: `scripts/youtube/state.json` (gitignored).
  - Records `uploads[media_id] -> {video_id, ...}` immediately after each upload (atomic write).
  - Records `playlists["teacher:<id>" | "collection:<id>"] -> {playlist_id, ...}`.
  - Records `playlist_items["<playlist_id>:<video_id>"]` to prevent duplicate entries.
  - Records `quota_ledger["YYYY-MM-DD"]` in `America/Los_Angeles` time and stops before exceeding `--daily-quota`.
- Rerunning the same command skips already-uploaded talks and already-created playlists/items.
- Passing `--privacy public` is rejected unless `--confirm-public` is explicitly supplied.
