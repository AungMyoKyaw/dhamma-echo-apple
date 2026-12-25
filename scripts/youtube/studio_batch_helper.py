#!/usr/bin/env python3
"""Helper for YouTube Studio browser uploads, reusing uploader.py logic."""
from __future__ import annotations

import argparse
import datetime as dt
import json
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import uploader


def repo_paths():
    root = uploader.repo_root()
    return (
        root / "Resources" / "dhamma.db",
        root / "scripts" / "youtube" / "state.json",
        root / "scripts" / "youtube" / "cache",
        root / "scripts" / "youtube" / "cache" / "brand_canvas_1280x720.png",
        root / "scripts" / "youtube" / "cache" / "skipped_studio.jsonl",
    )


def log_skip(skip_log: Path, media_id: int, teacher_id: int, teacher_name: str, title: str, url: str, reason: str):
    skip_log.parent.mkdir(parents=True, exist_ok=True)
    rec = {
        "media_id": media_id,
        "teacher_id": teacher_id,
        "teacher_name": teacher_name,
        "title": title,
        "url": url,
        "reason": reason,
        "skipped_at": dt.datetime.now(dt.timezone.utc).isoformat(),
    }
    with skip_log.open("a", encoding="utf-8") as f:
        f.write(json.dumps(rec, ensure_ascii=False) + "\n")


def load_skipped_ids(skip_log: Path) -> set[int]:
    if not skip_log.is_file():
        return set()
    ids = set()
    for line in skip_log.read_text(encoding="utf-8").splitlines():
        line = line.strip()
        if not line:
            continue
        try:
            ids.add(int(json.loads(line)["media_id"]))
        except Exception:
            continue
    return ids


def cmd_prepare(args):
    db_path, state_path, cache_dir, canvas_png, skip_log = repo_paths()
    state = uploader.load_state(state_path)
    exclude = {int(k) for k in state.get("uploads", {}).keys() if k.isdigit()}
    exclude |= load_skipped_ids(skip_log)

    conn = uploader.open_readonly_db(db_path)
    try:
        candidates = uploader.query_talks(
            conn,
            limit=args.scan_limit,
            featured_first=True,
            exclude_ids=exclude,
            include_uploaded=False,
        )
    finally:
        conn.close()

    prepared = []
    skipped = []
    for talk in candidates:
        if len(prepared) >= args.count:
            break
        mp3_path = cache_dir / f"talk_{talk.id}.mp3"
        mp4_path = cache_dir / f"talk_{talk.id}.mp4"
        try:
            uploader.download_audio(talk, mp3_path, timeout=120)
            uploader.render_mp4(canvas_png, mp3_path, mp4_path)
        except Exception as exc:
            reason = str(exc)
            log_skip(skip_log, talk.id, talk.teacher_id, talk.teacher_name, uploader.build_video_title(talk), talk.url, reason)
            skipped.append({"media_id": talk.id, "title": uploader.build_video_title(talk), "reason": reason})
            for p in (mp3_path, mp4_path):
                if p.exists():
                    p.unlink()
            continue

        pl = state.get("playlists", {}).get(f"teacher:{talk.teacher_id}", {})
        prepared.append({
            "id": talk.id,
            "title": uploader.build_video_title(talk),
            "description": uploader.build_video_description(talk),
            "tags": uploader.build_video_tags(talk),
            "teacher_id": talk.teacher_id,
            "teacher_name": talk.teacher_name,
            "language": talk.language,
            "playlist_id": pl.get("playlist_id"),
            "playlist_title": pl.get("title"),
            "mp4": str(mp4_path.resolve()),
            "mp4_size_mb": round(mp4_path.stat().st_size / (1024 * 1024), 2),
        })

    print(json.dumps({"prepared": prepared, "skipped": skipped}, ensure_ascii=False, indent=2))


def cmd_record(args):
    db_path, state_path, cache_dir, _, _ = repo_paths()
    state = uploader.load_state(state_path)
    conn = uploader.open_readonly_db(db_path)
    try:
        talks = uploader.query_talks(conn, limit=1, media_id=args.media_id, include_uploaded=True)
    finally:
        conn.close()
    if not talks:
        raise SystemExit(f"media_id {args.media_id} not found")
    talk = talks[0]
    now = dt.datetime.now(dt.timezone.utc).isoformat()
    state["uploads"][str(talk.id)] = {
        "video_id": args.video_id,
        "video_url": f"https://youtu.be/{args.video_id}",
        "title": uploader.build_video_title(talk),
        "teacher_id": talk.teacher_id,
        "teacher_name": talk.teacher_name,
        "language": talk.language,
        "privacy": "private",
        "uploaded_at": now,
        "via": "youtube_studio_web",
    }
    if args.playlist_added:
        pl = state.get("playlists", {}).get(f"teacher:{talk.teacher_id}", {})
        pl_id = pl.get("playlist_id")
        if pl_id:
            state["playlist_items"][f"{pl_id}:{args.video_id}"] = {
                "playlist_id": pl_id,
                "video_id": args.video_id,
                "playlist_item_id": "studio_ui",
                "added_at": now,
            }
    uploader.save_state(state_path, state)
    if not args.keep_media:
        for p in (cache_dir / f"talk_{talk.id}.mp3", cache_dir / f"talk_{talk.id}.mp4"):
            if p.exists():
                p.unlink()
    print(json.dumps({"recorded": talk.id, "video_id": args.video_id, "playlist_added": args.playlist_added}))


def main():
    ap = argparse.ArgumentParser()
    sub = ap.add_subparsers(dest="cmd", required=True)
    p1 = sub.add_parser("prepare")
    p1.add_argument("--count", type=int, default=1)
    p1.add_argument("--scan-limit", type=int, default=15)
    p2 = sub.add_parser("record")
    p2.add_argument("--media-id", type=int, required=True)
    p2.add_argument("--video-id", required=True)
    p2.add_argument("--playlist-added", action="store_true")
    p2.add_argument("--keep-media", action="store_true")
    args = ap.parse_args()
    if args.cmd == "prepare":
        cmd_prepare(args)
    else:
        cmd_record(args)


if __name__ == "__main__":
    main()
