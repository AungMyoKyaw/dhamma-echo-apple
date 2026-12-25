#!/usr/bin/env python3
"""Idempotent YouTube uploader for Dhamma Echo (@DhammaEchoApp).

Reads talks, teachers, and series (collections) strictly read-only from
Resources/dhamma.db, renders MP3 audio talks to 16:9 MP4 videos with the
Dhamma Echo app logo via ffmpeg, uploads them as private videos using
resumable YouTube Data API v3 uploads, and creates teacher + series
playlists idempotently while respecting daily API quota.

Secrets (client_secrets.json, token.json) are stored outside the repo under
~/my-home/.private/dhamma-echo-youtube by default and are never printed or logged.
"""

from __future__ import annotations

import argparse
import dataclasses
import datetime as dt
import json
import os
import random
import shutil
import sqlite3
import ssl
import subprocess
import sys
import tempfile
import time
import urllib.error
import urllib.parse
import urllib.request
from pathlib import Path
from typing import Any, Dict, List, Optional, Sequence, Tuple
from zoneinfo import ZoneInfo

# Matches Packages/DhammaCore/Sources/DhammaCore/Models/CatalogueModels.swift
FEATURED_TEACHER_IDS: Tuple[int, ...] = (16, 42, 40, 53, 61, 8, 55, 1307, 43)

# Matches Packages/DhammaCore/Sources/DhammaCore/Utilities/MediaURLResolver.swift
ALLOWED_HOSTS = frozenset({
    "dhammadownload.com",
    "www.dhammadownload.com",
    "www.abhidhammafoundation.org",
})

# YouTube Data API v3 quota costs (units per call; default daily quota = 10,000)
QUOTA_COST_VIDEO_INSERT = 1600
QUOTA_COST_PLAYLIST_INSERT = 50
QUOTA_COST_PLAYLIST_ITEM_INSERT = 50

YOUTUBE_UPLOAD_SCOPES = [
    "https://www.googleapis.com/auth/youtube.upload",
    "https://www.googleapis.com/auth/youtube",
]

YOUTUBE_TITLE_MAX = 100
YOUTUBE_DESC_MAX = 5000
YOUTUBE_PLAYLIST_TITLE_MAX = 150
YOUTUBE_TAGS_TOTAL_MAX = 500
YOUTUBE_CATEGORY_EDUCATION = "27"

DEFAULT_SECRETS_DIR = Path.home() / "my-home" / ".private" / "dhamma-echo-youtube"
PACIFIC_TZ = ZoneInfo("America/Los_Angeles")


@dataclasses.dataclass(frozen=True)
class CollectionRef:
    id: int
    name: str
    track_number: Optional[int]


@dataclasses.dataclass(frozen=True)
class TalkRecord:
    id: int
    title: str
    title_myanmar: Optional[str]
    media_type: str
    format: str
    language: str
    url: str
    teacher_id: int
    teacher_name: str
    source_page: Optional[str]
    collections: Tuple[CollectionRef, ...]

    @property
    def display_title(self) -> str:
        if self.title_myanmar and self.title_myanmar.strip():
            return self.title_myanmar.strip()
        return self.title.strip()


def repo_root() -> Path:
    return Path(__file__).resolve().parents[2]


def pacific_date_key() -> str:
    return dt.datetime.now(PACIFIC_TZ).strftime("%Y-%m-%d")


def normalize_and_candidate_urls(raw: str) -> List[str]:
    """Validate host allowlist, upgrade HTTP -> HTTPS, return fallback candidates."""
    trimmed = (raw or "").strip()
    if not trimmed:
        return []

    parsed = urllib.parse.urlsplit(trimmed)
    scheme = parsed.scheme.lower()
    if scheme not in ("http", "https"):
        return []
    host = (parsed.hostname or "").lower()
    if host not in ALLOWED_HOSTS:
        return []
    if parsed.port is not None or parsed.username is not None or parsed.password is not None:
        return []

    # Percent-encode path segments safely (handles Myanmar Unicode & spaces without double-encoding)
    safe_path = urllib.parse.quote(urllib.parse.unquote(parsed.path), safe="/:@!$&'()*+,;=-._~")
    safe_query = urllib.parse.quote(urllib.parse.unquote(parsed.query), safe="=&/:@!$'()*+,;-._~")

    if host in ("dhammadownload.com", "www.dhammadownload.com"):
        hosts = ["www.dhammadownload.com", "dhammadownload.com"]
    else:
        hosts = [host]

    return [
        urllib.parse.urlunsplit(("https", candidate_host, safe_path, safe_query, ""))
        for candidate_host in hosts
    ]


def open_readonly_db(db_path: Path) -> sqlite3.Connection:
    if not db_path.is_file():
        raise FileNotFoundError(f"Catalogue DB not found: {db_path}")
    uri = f"file:{urllib.parse.quote(str(db_path.resolve()))}?mode=ro"
    conn = sqlite3.connect(uri, uri=True)
    conn.row_factory = sqlite3.Row
    conn.execute("PRAGMA query_only = true")
    return conn


def query_talks(
    conn: sqlite3.Connection,
    *,
    limit: int,
    media_id: Optional[int] = None,
    teacher_id: Optional[int] = None,
    language: str = "all",
    featured_first: bool = True,
    exclude_ids: Optional[set] = None,
    include_uploaded: bool = False,
) -> List[TalkRecord]:
    clauses = ["m.type = 'audio'", "lower(m.format) = 'mp3'", "m.teacher_id IS NOT NULL"]
    params: List[Any] = []

    if media_id is not None:
        clauses.append("m.id = ?")
        params.append(media_id)
    if teacher_id is not None:
        clauses.append("m.teacher_id = ?")
        params.append(teacher_id)
    if language in ("myanmar", "english"):
        clauses.append("lower(m.language) = ?")
        params.append(language)

    sql = f"""
        SELECT
            m.id,
            m.title,
            m.title_myanmar,
            m.type,
            m.format,
            m.language,
            m.url,
            m.teacher_id,
            COALESCE(NULLIF(trim(t.name), ''), 'Unknown Teacher') AS teacher_name,
            m.source_page
        FROM media m
        LEFT JOIN teachers t ON t.id = m.teacher_id
        WHERE {' AND '.join(clauses)}
        ORDER BY m.id ASC
    """
    rows = conn.execute(sql, params).fetchall()

    # Load collections for selected media in one query
    rank_map = {tid: idx for idx, tid in enumerate(FEATURED_TEACHER_IDS)}
    candidates: List[sqlite3.Row] = []
    for row in rows:
        if not include_uploaded and exclude_ids and int(row["id"]) in exclude_ids:
            continue
        if not normalize_and_candidate_urls(row["url"]):
            continue
        candidates.append(row)

    if featured_first and media_id is None:
        candidates.sort(key=lambda r: (rank_map.get(int(r["teacher_id"]), len(rank_map)), int(r["id"])))

    selected = candidates[: max(0, limit)]
    if not selected:
        return []

    selected_ids = [int(r["id"]) for r in selected]
    placeholders = ",".join("?" for _ in selected_ids)
    coll_rows = conn.execute(
        f"""
        SELECT mc.media_id, c.id AS collection_id, c.name, mc.track_number
        FROM media_collections mc
        JOIN collections c ON c.id = mc.collection_id
        WHERE mc.media_id IN ({placeholders})
          AND lower(COALESCE(c.type, 'audio')) = 'audio'
        ORDER BY c.id ASC, mc.track_number ASC
        """,
        selected_ids,
    ).fetchall()

    coll_by_media: Dict[int, List[CollectionRef]] = {}
    for cr in coll_rows:
        mid = int(cr["media_id"])
        name = (cr["name"] or "").strip()
        if not name:
            continue
        coll_by_media.setdefault(mid, []).append(
            CollectionRef(
                id=int(cr["collection_id"]),
                name=name,
                track_number=int(cr["track_number"]) if cr["track_number"] is not None else None,
            )
        )

    result: List[TalkRecord] = []
    for row in selected:
        mid = int(row["id"])
        result.append(
            TalkRecord(
                id=mid,
                title=(row["title"] or "").strip(),
                title_myanmar=row["title_myanmar"],
                media_type=(row["type"] or "audio").strip(),
                format=(row["format"] or "mp3").strip().lower(),
                language=(row["language"] or "myanmar").strip().lower(),
                url=(row["url"] or "").strip(),
                teacher_id=int(row["teacher_id"]),
                teacher_name=(row["teacher_name"] or "").strip(),
                source_page=row["source_page"],
                collections=tuple(coll_by_media.get(mid, ())),
            )
        )
    return result


def load_state(state_path: Path) -> Dict[str, Any]:
    if not state_path.is_file():
        return {
            "version": 1,
            "uploads": {},
            "playlists": {},
            "playlist_items": {},
            "quota_ledger": {},
        }
    with state_path.open("r", encoding="utf-8") as f:
        data = json.load(f)
    data.setdefault("version", 1)
    data.setdefault("uploads", {})
    data.setdefault("playlists", {})
    data.setdefault("playlist_items", {})
    data.setdefault("quota_ledger", {})
    return data


def save_state(state_path: Path, state: Dict[str, Any]) -> None:
    state_path.parent.mkdir(parents=True, exist_ok=True)
    fd, tmp_name = tempfile.mkstemp(prefix=".state.", suffix=".tmp", dir=str(state_path.parent))
    try:
        with os.fdopen(fd, "w", encoding="utf-8") as f:
            json.dump(state, f, indent=2, ensure_ascii=False, sort_keys=True)
            f.write("\n")
        os.replace(tmp_name, state_path)
    except Exception:
        if os.path.exists(tmp_name):
            os.unlink(tmp_name)
        raise


def quota_used_today(state: Dict[str, Any]) -> int:
    return int(state.get("quota_ledger", {}).get(pacific_date_key(), 0))


def record_quota(state: Dict[str, Any], units: int) -> None:
    key = pacific_date_key()
    ledger = state.setdefault("quota_ledger", {})
    ledger[key] = int(ledger.get(key, 0)) + units


def truncate_chars(text: str, max_len: int) -> str:
    text = text.strip()
    if len(text) <= max_len:
        return text
    if max_len <= 1:
        return text[:max_len]
    return text[: max_len - 1].rstrip() + "…"


def build_video_title(talk: TalkRecord) -> str:
    base = talk.display_title
    suffix = f" | {talk.teacher_name}"
    if len(base) + len(suffix) <= YOUTUBE_TITLE_MAX:
        return base + suffix
    return truncate_chars(base, YOUTUBE_TITLE_MAX)


def build_video_description(talk: TalkRecord) -> str:
    lines: List[str] = [
        talk.display_title,
        "",
        f"Teacher: {talk.teacher_name}",
        f"Language: {talk.language.title()}",
    ]
    if talk.collections:
        series_names = ", ".join(c.name for c in talk.collections)
        lines.append(f"Series: {series_names}")
    source_url = (talk.source_page or "").strip() or talk.url
    parsed_host = urllib.parse.urlsplit(source_url).hostname or "dhammadownload.com"
    lines.extend([
        "",
        f"Source catalogue: {parsed_host}",
        f"Dhamma Echo DB ID: {talk.id}",
        "",
        "Shared via Dhamma Echo (@DhammaEchoApp) — Dhamma, without the noise.",
    ])
    return truncate_chars("\n".join(lines), YOUTUBE_DESC_MAX)


def build_video_tags(talk: TalkRecord) -> List[str]:
    raw_tags = [
        "Dhamma",
        "Dhamma Echo",
        "Theravada",
        "Buddhism",
        "Myanmar" if talk.language == "myanmar" else "English",
        talk.teacher_name,
    ]
    for coll in talk.collections:
        raw_tags.append(coll.name)

    tags: List[str] = []
    seen = set()
    total_len = 0
    for item in raw_tags:
        cleaned = item.replace("<", "").replace(">", "").strip()
        if not cleaned:
            continue
        cleaned = cleaned[:60].strip()
        low = cleaned.lower()
        if low in seen:
            continue
        # YouTube counts combined tag length + commas/quotes overhead
        projected = total_len + len(cleaned) + (2 if " " in cleaned else 0) + (1 if tags else 0)
        if projected > YOUTUBE_TAGS_TOTAL_MAX:
            break
        tags.append(cleaned)
        seen.add(low)
        total_len = projected
    return tags


def estimate_plan_quota(
    talks: Sequence[TalkRecord],
    state: Dict[str, Any],
    *,
    skip_playlists: bool,
) -> Tuple[int, Dict[str, int], List[Tuple[str, str]]]:
    """Return (total_units, breakdown, planned_new_playlists)."""
    uploads = state.get("uploads", {})
    existing_playlists = state.get("playlists", {})
    existing_items = state.get("playlist_items", {})

    video_inserts = 0
    playlist_inserts = 0
    playlist_item_inserts = 0
    planned_playlists: List[Tuple[str, str]] = []
    seen_new_pl = set()

    for talk in talks:
        already_uploaded = str(talk.id) in uploads
        if not already_uploaded:
            video_inserts += 1

        if skip_playlists:
            continue

        pl_targets: List[Tuple[str, str]] = [(f"teacher:{talk.teacher_id}", talk.teacher_name)]
        for coll in talk.collections:
            pl_targets.append((f"collection:{coll.id}", f"{coll.name} — {talk.teacher_name}"))

        vid_id = uploads.get(str(talk.id), {}).get("video_id")
        for pl_key, pl_title in pl_targets:
            if pl_key not in existing_playlists and pl_key not in seen_new_pl:
                playlist_inserts += 1
                seen_new_pl.add(pl_key)
                planned_playlists.append((pl_key, truncate_chars(pl_title, YOUTUBE_PLAYLIST_TITLE_MAX)))

            existing_pl_id = existing_playlists.get(pl_key, {}).get("playlist_id")
            if vid_id and existing_pl_id and f"{existing_pl_id}:{vid_id}" in existing_items:
                continue
            playlist_item_inserts += 1

    total = (
        video_inserts * QUOTA_COST_VIDEO_INSERT
        + playlist_inserts * QUOTA_COST_PLAYLIST_INSERT
        + playlist_item_inserts * QUOTA_COST_PLAYLIST_ITEM_INSERT
    )
    breakdown = {
        "video_inserts": video_inserts,
        "playlist_inserts": playlist_inserts,
        "playlist_item_inserts": playlist_item_inserts,
    }
    return total, breakdown, planned_playlists


def default_logo_path(root: Path) -> Optional[Path]:
    candidates = [
        root.parent / "dhamma-echo" / "icons" / "app-icon.png",
        root / "scripts" / "youtube" / "assets" / "app-icon.png",
    ]
    for path in candidates:
        if path.is_file():
            return path
    return None


def generate_brand_canvas(output_png: Path, logo_path: Optional[Path]) -> Path:
    """Create a 1280x720 Bagan Manuscript dark-lacquer canvas with the app logo."""
    from PIL import Image, ImageDraw, ImageFont

    width, height = 1280, 720
    # Monastic Lacquer background (#241611)
    canvas = Image.new("RGB", (width, height), (36, 22, 17))
    draw = ImageDraw.Draw(canvas)

    # Subtle outer warm gold hairline frame
    gold = (224, 196, 134)
    draw.rounded_rectangle((36, 36, width - 36, height - 36), radius=24, outline=(112, 86, 56), width=2)

    if logo_path and logo_path.is_file():
        icon = Image.open(logo_path).convert("RGBA")
        icon_size = 320
        icon = icon.resize((icon_size, icon_size), Image.Resampling.LANCZOS)

        # Rounded mask
        mask = Image.new("L", (icon_size, icon_size), 0)
        mask_draw = ImageDraw.Draw(mask)
        mask_draw.rounded_rectangle((0, 0, icon_size, icon_size), radius=68, fill=255)

        x = (width - icon_size) // 2
        y = 140
        canvas.paste(icon, (x, y), mask)
    else:
        # Fallback concentric gold ring motif matching Resources/AppIcon.icon
        cx, cy = width // 2, 300
        for r, w, color in ((140, 8, gold), (96, 6, (247, 243, 234)), (56, 5, (247, 243, 234))):
            draw.ellipse((cx - r, cy - r, cx + r, cy + r), outline=color, width=w)
        draw.ellipse((cx - 16, cy - 16, cx + 16, cy + 16), fill=(247, 243, 234))

    # ASCII branding label (avoids broken complex-script shaping in headless Pillow)
    title_font = None
    subtitle_font = None
    font_candidates = [
        repo_root() / "Resources" / "Fonts" / "source-serif-4-latin.ttf",
        Path("/System/Library/Fonts/Supplemental/Georgia.ttf"),
        Path("/System/Library/Fonts/Helvetica.ttc"),
    ]
    for fp in font_candidates:
        if fp.is_file():
            try:
                title_font = ImageFont.truetype(str(fp), 48)
                subtitle_font = ImageFont.truetype(str(fp), 24)
                break
            except Exception:
                continue
    if title_font is None:
        title_font = ImageFont.load_default()
        subtitle_font = ImageFont.load_default()

    brand = "Dhamma Echo"
    tagline = "DHAMMA, WITHOUT THE NOISE"
    bbox = draw.textbbox((0, 0), brand, font=title_font)
    tw = bbox[2] - bbox[0]
    draw.text(((width - tw) // 2, 505), brand, fill=(247, 243, 234), font=title_font)

    sbbox = draw.textbbox((0, 0), tagline, font=subtitle_font)
    sw = sbbox[2] - sbbox[0]
    draw.text(((width - sw) // 2, 568), tagline, fill=gold, font=subtitle_font)

    output_png.parent.mkdir(parents=True, exist_ok=True)
    canvas.save(output_png, format="PNG")
    return output_png


def download_audio(talk: TalkRecord, dest_mp3: Path, timeout: int = 120) -> Path:
    if dest_mp3.is_file() and dest_mp3.stat().st_size > 0:
        return dest_mp3

    candidates = normalize_and_candidate_urls(talk.url)
    if not candidates:
        raise ValueError(f"Talk {talk.id} has unsupported or disallowed URL host")

    dest_mp3.parent.mkdir(parents=True, exist_ok=True)
    part_path = dest_mp3.with_suffix(".mp3.part")
    last_err: Optional[Exception] = None

    for url in candidates:
        try:
            ssl_ctx = None
            try:
                import certifi
                ssl_ctx = ssl.create_default_context(cafile=certifi.where())
            except ImportError:
                ssl_ctx = ssl.create_default_context()
            req = urllib.request.Request(
                url,
                headers={"User-Agent": "DhammaEchoYouTubeUploader/1.0 (+https://dhammaecho.app)"},
            )
            with urllib.request.urlopen(req, timeout=timeout, context=ssl_ctx) as resp, part_path.open("wb") as out:
                shutil.copyfileobj(resp, out, length=1024 * 1024)
            if part_path.stat().st_size == 0:
                raise RuntimeError("Downloaded audio file is empty")
            os.replace(part_path, dest_mp3)
            return dest_mp3
        except Exception as exc:
            last_err = exc
            if part_path.exists():
                part_path.unlink()
            continue

    raise RuntimeError(f"Failed to download audio for talk {talk.id}: {last_err}")


def render_mp4(
    canvas_png: Path,
    audio_mp3: Path,
    output_mp4: Path,
    *,
    max_duration_seconds: Optional[int] = None,
) -> Path:
    if output_mp4.is_file() and output_mp4.stat().st_size > 0 and max_duration_seconds is None:
        return output_mp4

    output_mp4.parent.mkdir(parents=True, exist_ok=True)
    tmp_mp4 = output_mp4.with_suffix(".tmp.mp4")
    cmd = [
        "ffmpeg",
        "-y",
        "-hide_banner",
        "-loglevel",
        "error",
        "-loop",
        "1",
        "-framerate",
        "1",
        "-i",
        str(canvas_png),
        "-i",
        str(audio_mp3),
    ]
    if max_duration_seconds is not None and max_duration_seconds > 0:
        cmd.extend(["-t", str(max_duration_seconds)])
    cmd.extend([
        "-c:v",
        "libx264",
        "-tune",
        "stillimage",
        "-preset",
        "veryfast",
        "-pix_fmt",
        "yuv420p",
        "-r",
        "1",
        "-c:a",
        "aac",
        "-b:a",
        "128k",
        "-ac",
        "2",
        "-shortest",
        "-movflags",
        "+faststart",
        str(tmp_mp4),
    ])

    subprocess.run(cmd, check=True)
    os.replace(tmp_mp4, output_mp4)
    return output_mp4


def build_youtube_client(secrets_dir: Path):
    """Authenticate via cached OAuth token or interactive local-server flow."""
    from google.auth.transport.requests import Request
    from google.oauth2.credentials import Credentials
    from google_auth_oauthlib.flow import InstalledAppFlow
    from googleapiclient.discovery import build

    client_secrets = secrets_dir / "client_secrets.json"
    token_path = secrets_dir / "token.json"

    creds = None
    if token_path.is_file():
        creds = Credentials.from_authorized_user_file(str(token_path), YOUTUBE_UPLOAD_SCOPES)

    if not creds or not creds.valid:
        if creds and creds.expired and creds.refresh_token:
            creds.refresh(Request())
        else:
            if not client_secrets.is_file():
                raise FileNotFoundError(
                    f"OAuth client secrets not found at {client_secrets}. "
                    "Create a Desktop OAuth client in Google Cloud Console (project: dhamma-echo-youtube), "
                    "download the JSON, and save it to that gitignored path."
                )
            flow = InstalledAppFlow.from_client_secrets_file(str(client_secrets), YOUTUBE_UPLOAD_SCOPES)
            if not flow.client_config.get("client_secret"):
                raise ValueError(
                    f"OAuth client secrets file {client_secrets} is missing 'client_secret'. "
                    "Google's token endpoint requires client_secret for Desktop app OAuth clients even with PKCE. "
                    "In Google Cloud Console -> APIs & Services -> Credentials (project: dhamma-echo-youtube), "
                    "click your Desktop app client and '+ Add secret' (or create a new Desktop app client), "
                    "download the JSON immediately, replace client_secrets.json, and chmod 600 it."
                )
            creds = flow.run_local_server(port=0, prompt="select_account")

        secrets_dir.mkdir(parents=True, exist_ok=True)
        token_path.write_text(creds.to_json(), encoding="utf-8")
        os.chmod(token_path, 0o600)

    return build("youtube", "v3", credentials=creds, cache_discovery=False)


def retry_upload_chunk(request):
    from googleapiclient.errors import HttpError

    max_retries = 8
    retry = 0
    response = None
    while response is None:
        try:
            status, response = request.next_chunk()
            if status:
                pct = int(status.progress() * 100)
                print(f"  upload progress: {pct}%", flush=True)
        except HttpError as err:
            if err.resp.status in (500, 502, 503, 504) and retry < max_retries:
                retry += 1
                sleep_s = min(60.0, (2 ** retry) + random.random())
                print(f"  transient HTTP {err.resp.status}; retrying in {sleep_s:.1f}s...", flush=True)
                time.sleep(sleep_s)
                continue
            raise
    return response


def upload_video(youtube, mp4_path: Path, talk: TalkRecord, privacy: str) -> str:
    from googleapiclient.http import MediaFileUpload

    lang_code = "my" if talk.language == "myanmar" else "en"
    body = {
        "snippet": {
            "title": build_video_title(talk),
            "description": build_video_description(talk),
            "tags": build_video_tags(talk),
            "categoryId": YOUTUBE_CATEGORY_EDUCATION,
            "defaultLanguage": lang_code,
            "defaultAudioLanguage": lang_code,
        },
        "status": {
            "privacyStatus": privacy,
            "selfDeclaredMadeForKids": False,
        },
    }
    media = MediaFileUpload(str(mp4_path), mimetype="video/mp4", chunksize=8 * 1024 * 1024, resumable=True)
    request = youtube.videos().insert(part="snippet,status", body=body, media_body=media)
    response = retry_upload_chunk(request)
    return str(response["id"])


def ensure_playlist(
    youtube,
    state: Dict[str, Any],
    state_path: Path,
    *,
    key: str,
    title: str,
    description: str,
    privacy: str,
    daily_quota: int,
) -> Optional[str]:
    existing = state.get("playlists", {}).get(key)
    if existing and existing.get("playlist_id"):
        return str(existing["playlist_id"])

    if quota_used_today(state) + QUOTA_COST_PLAYLIST_INSERT > daily_quota:
        print(f"  quota guard: skipping playlist creation for {key} (daily limit reached)", flush=True)
        return None

    clean_title = truncate_chars(title, YOUTUBE_PLAYLIST_TITLE_MAX)
    body = {
        "snippet": {
            "title": clean_title,
            "description": truncate_chars(description, YOUTUBE_DESC_MAX),
        },
        "status": {"privacyStatus": privacy},
    }
    resp = youtube.playlists().insert(part="snippet,status", body=body).execute()
    pl_id = str(resp["id"])
    state["playlists"][key] = {
        "playlist_id": pl_id,
        "title": clean_title,
        "privacy": privacy,
        "created_at": dt.datetime.now(dt.timezone.utc).isoformat(),
    }
    record_quota(state, QUOTA_COST_PLAYLIST_INSERT)
    save_state(state_path, state)
    print(f"  created playlist {pl_id}: {clean_title}", flush=True)
    return pl_id


def ensure_playlist_item(
    youtube,
    state: Dict[str, Any],
    state_path: Path,
    *,
    playlist_id: str,
    video_id: str,
    daily_quota: int,
) -> bool:
    item_key = f"{playlist_id}:{video_id}"
    if item_key in state.get("playlist_items", {}):
        return False

    if quota_used_today(state) + QUOTA_COST_PLAYLIST_ITEM_INSERT > daily_quota:
        print(f"  quota guard: skipping playlistItem {item_key} (daily limit reached)", flush=True)
        return False

    body = {
        "snippet": {
            "playlistId": playlist_id,
            "resourceId": {"kind": "youtube#video", "videoId": video_id},
        }
    }
    resp = youtube.playlistItems().insert(part="snippet", body=body).execute()
    state["playlist_items"][item_key] = {
        "playlist_item_id": str(resp.get("id", "")),
        "playlist_id": playlist_id,
        "video_id": video_id,
        "added_at": dt.datetime.now(dt.timezone.utc).isoformat(),
    }
    record_quota(state, QUOTA_COST_PLAYLIST_ITEM_INSERT)
    save_state(state_path, state)
    print(f"  added video {video_id} -> playlist {playlist_id}", flush=True)
    return True


def parse_args(argv: Optional[Sequence[str]] = None) -> argparse.Namespace:
    root = repo_root()
    p = argparse.ArgumentParser(description="Upload Dhamma Echo audio talks to YouTube idempotently.")
    p.add_argument("--db", type=Path, default=root / "Resources" / "dhamma.db", help="Path to read-only dhamma.db")
    p.add_argument("--state", type=Path, default=root / "scripts" / "youtube" / "state.json", help="Sidecar state JSON")
    p.add_argument("--secrets-dir", type=Path, default=DEFAULT_SECRETS_DIR, help="Directory holding client_secrets.json and token.json")
    p.add_argument("--logo", type=Path, default=None, help="Optional PNG logo override for video canvas")
    p.add_argument("--cache-dir", type=Path, default=root / "scripts" / "youtube" / "cache", help="Temp cache for MP3/MP4")
    p.add_argument("--limit", type=int, default=6, help="Max talks to process in this run (default: 6)")
    p.add_argument("--daily-quota", type=int, default=10000, help="Daily YouTube Data API quota budget (default: 10000)")
    p.add_argument("--media-id", type=int, default=None, help="Target a single media.id (e.g. test upload)")
    p.add_argument("--teacher-id", type=int, default=None, help="Filter talks to a single teacher_id")
    p.add_argument("--language", choices=("all", "myanmar", "english"), default="all")
    p.add_argument("--no-featured-first", action="store_true", help="Disable FeaturedTeachers ordering")
    p.add_argument("--privacy", choices=("private", "unlisted", "public"), default="private", help="Upload privacy (default: private)")
    p.add_argument("--confirm-public", action="store_true", help="Required safety flag if --privacy public is requested")
    p.add_argument("--skip-playlists", action="store_true", help="Do not create/update teacher or series playlists")
    p.add_argument("--dry-run", action="store_true", help="Preview planned uploads, playlists, and quota without calling API")
    p.add_argument("--render-only", action="store_true", help="Download audio and render MP4 locally without uploading")
    p.add_argument("--max-duration-seconds", type=int, default=None, help="Trim rendered MP4 duration (local test only)")
    p.add_argument("--keep-media", action="store_true", help="Keep downloaded MP3 and rendered MP4 after upload")
    p.add_argument("--include-uploaded", action="store_true", help="Allow selecting already-uploaded talks (e.g. to sync playlists)")
    return p.parse_args(argv)


def main(argv: Optional[Sequence[str]] = None) -> int:
    args = parse_args(argv)

    if args.privacy == "public" and not args.confirm_public:
        print("Refusing to upload as public without --confirm-public. Keeping uploads private is required.", file=sys.stderr)
        return 2

    if args.limit < 0:
        print("--limit must be >= 0", file=sys.stderr)
        return 2

    state = load_state(args.state)
    uploaded_ids = {int(k) for k in state.get("uploads", {}).keys() if k.isdigit()}

    conn = open_readonly_db(args.db)
    try:
        talks = query_talks(
            conn,
            limit=args.limit,
            media_id=args.media_id,
            teacher_id=args.teacher_id,
            language=args.language,
            featured_first=not args.no_featured_first,
            exclude_ids=uploaded_ids,
            include_uploaded=args.include_uploaded or (args.media_id is not None),
        )
    finally:
        conn.close()

    used_today = quota_used_today(state)
    remaining_today = max(0, args.daily_quota - used_today)
    est_total, est_breakdown, new_playlists = estimate_plan_quota(
        talks, state, skip_playlists=args.skip_playlists
    )

    if args.dry_run:
        print(f"DRY RUN — {len(talks)} planned talk(s) (privacy={args.privacy}, language={args.language})")
        print(f"Daily quota ({pacific_date_key()} PT): used={used_today}, remaining={remaining_today}/{args.daily_quota}")
        print(
            f"Estimated cost: {est_total} units "
            f"(videos.insert={est_breakdown['video_inserts']}×{QUOTA_COST_VIDEO_INSERT}, "
            f"playlists.insert={est_breakdown['playlist_inserts']}×{QUOTA_COST_PLAYLIST_INSERT}, "
            f"playlistItems.insert={est_breakdown['playlist_item_inserts']}×{QUOTA_COST_PLAYLIST_ITEM_INSERT})"
        )
        print()
        for idx, talk in enumerate(talks, start=1):
            status = "ALREADY_UPLOADED" if str(talk.id) in state["uploads"] else "UPLOAD"
            print(f"[{idx}] {status} media.id={talk.id} ({talk.language}, {talk.format})")
            print(f"    Title:    {build_video_title(talk)}")
            print(f"    Teacher:  [{talk.teacher_id}] {talk.teacher_name}")
            if talk.collections:
                print(f"    Series:   " + ", ".join(f"[{c.id}] {c.name}" for c in talk.collections))
            print(f"    Tags:     {len(build_video_tags(talk))} tags")
            print(f"    URL host: {urllib.parse.urlsplit(talk.url).hostname}")
        if new_playlists:
            print()
            print(f"Planned new playlists ({len(new_playlists)}):")
            for pl_key, pl_title in new_playlists:
                print(f"  - {pl_key}: {pl_title}")
        return 0

    if not talks:
        print("No matching talks to process.")
        return 0

    logo_path = args.logo if args.logo else default_logo_path(repo_root())
    canvas_png = args.cache_dir / "brand_canvas_1280x720.png"
    generate_brand_canvas(canvas_png, logo_path)
    print(f"Canvas ready: {canvas_png} (logo={logo_path or 'svg-fallback'})", flush=True)

    if args.render_only:
        for talk in talks:
            mp3_path = args.cache_dir / f"talk_{talk.id}.mp3"
            mp4_path = args.cache_dir / f"talk_{talk.id}.mp4"
            print(f"Downloading talk {talk.id}...", flush=True)
            download_audio(talk, mp3_path)
            print(f"Rendering MP4 for talk {talk.id}...", flush=True)
            render_mp4(canvas_png, mp3_path, mp4_path, max_duration_seconds=args.max_duration_seconds)
            size_mb = mp4_path.stat().st_size / (1024 * 1024)
            print(f"Rendered {mp4_path} ({size_mb:.2f} MiB)", flush=True)
        return 0

    youtube = build_youtube_client(args.secrets_dir)

    for talk in talks:
        upload_rec = state["uploads"].get(str(talk.id))
        video_id: Optional[str] = upload_rec.get("video_id") if upload_rec else None

        if not video_id:
            if quota_used_today(state) + QUOTA_COST_VIDEO_INSERT > args.daily_quota:
                print(
                    f"Stopping before talk {talk.id}: insufficient daily quota "
                    f"(used={quota_used_today(state)}/{args.daily_quota}, need {QUOTA_COST_VIDEO_INSERT}).",
                    flush=True,
                )
                break

            mp3_path = args.cache_dir / f"talk_{talk.id}.mp3"
            mp4_path = args.cache_dir / f"talk_{talk.id}.mp4"
            print(f"Processing talk {talk.id}: {build_video_title(talk)}", flush=True)
            download_audio(talk, mp3_path)
            render_mp4(canvas_png, mp3_path, mp4_path, max_duration_seconds=args.max_duration_seconds)

            video_id = upload_video(youtube, mp4_path, talk, privacy=args.privacy)
            state["uploads"][str(talk.id)] = {
                "video_id": video_id,
                "title": build_video_title(talk),
                "teacher_id": talk.teacher_id,
                "teacher_name": talk.teacher_name,
                "language": talk.language,
                "privacy": args.privacy,
                "uploaded_at": dt.datetime.now(dt.timezone.utc).isoformat(),
            }
            record_quota(state, QUOTA_COST_VIDEO_INSERT)
            save_state(state_path=args.state, state=state)
            print(f"Uploaded media.id={talk.id} -> video_id={video_id} ({args.privacy})", flush=True)

            if not args.keep_media:
                for p in (mp3_path, mp4_path):
                    if p.exists():
                        p.unlink()
        else:
            print(f"Skipping upload for media.id={talk.id} (already uploaded as {video_id})", flush=True)

        if args.skip_playlists or not video_id:
            continue

        teacher_pl_id = ensure_playlist(
            youtube,
            state,
            args.state,
            key=f"teacher:{talk.teacher_id}",
            title=talk.teacher_name,
            description=f"Dhamma talks by {talk.teacher_name} — curated by Dhamma Echo (@DhammaEchoApp).",
            privacy=args.privacy,
            daily_quota=args.daily_quota,
        )
        if teacher_pl_id:
            ensure_playlist_item(
                youtube,
                state,
                args.state,
                playlist_id=teacher_pl_id,
                video_id=video_id,
                daily_quota=args.daily_quota,
            )

        for coll in talk.collections:
            coll_pl_id = ensure_playlist(
                youtube,
                state,
                args.state,
                key=f"collection:{coll.id}",
                title=f"{coll.name} — {talk.teacher_name}",
                description=(
                    f"Series: {coll.name}\nTeacher: {talk.teacher_name}\n"
                    "Curated by Dhamma Echo (@DhammaEchoApp)."
                ),
                privacy=args.privacy,
                daily_quota=args.daily_quota,
            )
            if coll_pl_id:
                ensure_playlist_item(
                    youtube,
                    state,
                    args.state,
                    playlist_id=coll_pl_id,
                    video_id=video_id,
                    daily_quota=args.daily_quota,
                )

    print(
        f"Done. Daily quota recorded ({pacific_date_key()} PT): "
        f"{quota_used_today(state)}/{args.daily_quota} units.",
        flush=True,
    )
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
