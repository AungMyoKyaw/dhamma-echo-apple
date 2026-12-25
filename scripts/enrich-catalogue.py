#!/usr/bin/env python3
"""Resumable, opt-in metadata enricher for Resources/dhamma.db.

Probes allowlisted HTTPS hosts with HEAD requests to populate media.file_size,
optionally merges local Myanmar-script metadata from JSON, and rebuilds media_fts.
"""

import argparse
import json
import sqlite3
import time
import urllib.error
import urllib.parse
import urllib.request
from pathlib import Path

ALLOWED_HOSTS = {
    "dhammadownload.com",
    "www.dhammadownload.com",
    "www.abhidhammafoundation.org",
}
FEATURED_TEACHER_IDS = (16, 42, 40, 53, 61, 8, 55, 1307, 43)


def validate_https_url(raw: str) -> str | None:
    parsed = urllib.parse.urlparse(raw.strip())
    if parsed.scheme.lower() not in {"http", "https"}:
        return None
    host = (parsed.hostname or "").lower()
    if host not in ALLOWED_HOSTS or parsed.port is not None or parsed.username is not None or parsed.password is not None:
        return None
    return urllib.parse.urlunparse(("https", host, parsed.path, parsed.params, parsed.query, ""))


def probe_content_length(url: str, timeout: float = 10.0) -> int | None:
    req = urllib.request.Request(url, method="HEAD", headers={"User-Agent": "DhammaEchoEnricher/1.0"})
    try:
        with urllib.request.urlopen(req, timeout=timeout) as resp:
            raw_len = resp.headers.get("Content-Length")
            if raw_len and raw_len.isdigit():
                return int(raw_len)
    except (urllib.error.URLError, TimeoutError, ValueError):
        return None
    return None


def apply_metadata_json(conn: sqlite3.Connection, metadata_path: Path, dry_run: bool) -> int:
    payload = json.loads(metadata_path.read_text(encoding="utf-8"))
    updated = 0
    for teacher in payload.get("teachers", []):
        if not dry_run:
            conn.execute(
                "UPDATE teachers SET name_myanmar = COALESCE(?, name_myanmar), "
                "description = COALESCE(?, description) WHERE id = ?",
                (teacher.get("name_myanmar"), teacher.get("description"), teacher["id"]),
            )
        updated += 1
    for item in payload.get("media", []):
        if not dry_run:
            conn.execute(
                "UPDATE media SET title_myanmar = COALESCE(?, title_myanmar), "
                "duration = COALESCE(?, duration), file_size = COALESCE(?, file_size) WHERE id = ?",
                (item.get("title_myanmar"), item.get("duration"), item.get("file_size"), item["id"]),
            )
        updated += 1
    if not dry_run:
        conn.commit()
    return updated


def rebuild_fts(conn: sqlite3.Connection) -> None:
    conn.execute("DROP TABLE IF EXISTS media_fts")
    conn.execute(
        "CREATE VIRTUAL TABLE media_fts USING fts5(title, title_myanmar, teacher_name, tokenize='unicode61')"
    )
    conn.execute(
        "INSERT INTO media_fts(rowid, title, title_myanmar, teacher_name) "
        "SELECT m.id, COALESCE(m.title, ''), COALESCE(m.title_myanmar, ''), COALESCE(t.name, '') "
        "FROM media m LEFT JOIN teachers t ON t.id = m.teacher_id"
    )
    conn.execute("INSERT INTO media_fts(media_fts) VALUES('optimize')")
    conn.commit()


def main() -> None:
    parser = argparse.ArgumentParser(description="Opt-in resumable enricher for dhamma.db.")
    parser.add_argument(
        "--db",
        default=str(Path(__file__).resolve().parents[1] / "Resources" / "dhamma.db"),
        help="Path to dhamma.db",
    )
    parser.add_argument("--limit", type=int, default=50, help="Maximum remote HEAD probes per run")
    parser.add_argument("--featured-only", action="store_true", help="Only probe talks from featured teachers")
    parser.add_argument("--delay", type=float, default=0.35, help="Delay in seconds between remote requests")
    parser.add_argument("--metadata-json", type=Path, help="Optional JSON file with Myanmar names/bios/durations")
    parser.add_argument("--dry-run", action="store_true", help="Preview candidates without mutating DB or making requests")
    args = parser.parse_args()

    conn = sqlite3.connect(args.db)
    try:
        if args.metadata_json:
            count = apply_metadata_json(conn, args.metadata_json, args.dry_run)
            print(f"Processed {count} records from {args.metadata_json}")

        where = ["file_size IS NULL", "LOWER(COALESCE(format, '')) IN ('mp3', 'mp4', 'pdf')"]
        params: list[object] = []
        if args.featured_only:
            placeholders = ",".join("?" for _ in FEATURED_TEACHER_IDS)
            where.append(f"teacher_id IN ({placeholders})")
            params.extend(FEATURED_TEACHER_IDS)
        params.append(max(0, args.limit))

        rows = conn.execute(
            f"SELECT id, url FROM media WHERE {' AND '.join(where)} ORDER BY id ASC LIMIT ?",
            params,
        ).fetchall()

        print(f"Selected {len(rows)} candidate rows (dry_run={args.dry_run})")
        if args.dry_run or not rows:
            return

        updated = 0
        for media_id, raw_url in rows:
            safe_url = validate_https_url(raw_url or "")
            if not safe_url:
                continue
            size = probe_content_length(safe_url)
            if size is not None:
                conn.execute("UPDATE media SET file_size = ? WHERE id = ?", (size, media_id))
                conn.commit()
                updated += 1
            time.sleep(max(0.0, args.delay))

        if updated > 0 or args.metadata_json:
            rebuild_fts(conn)
        print(f"Updated file_size on {updated} rows.")
    finally:
        conn.close()


if __name__ == "__main__":
    main()
