#!/usr/bin/env python3
"""Resumable metadata enricher & Unicode cleaner for Resources/dhamma.db.

Supports:
  --clean-unicode       Strips erroneous spaces before Myanmar combining marks and merges duplicate teacher 904 -> 24.
  --seed-featured-bios  Populates factual bilingual bios for the 9 featured teachers.
  --limit N             Probes up to N allowlisted HTTPS files concurrently for file_size (and optional MP3/MP4 duration).
"""

import argparse
import concurrent.futures
import json
import re
import sqlite3
import subprocess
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
CURATED_MEDIA_IDS = (7283, 20099, 2576, 15183, 29328, 7284, 7279, 20100, 2577, 15184)

MYANMAR_COMBINING_SPACE_RE = re.compile(
    r"([\u1000-\u109F\uAA60-\uAA7F])\s+([\u102B-\u103F\u1056-\u1059\u105E-\u1060\u1062-\u1064\u1067-\u106D\u1071-\u1074\u1082-\u108D\u108F\u109A-\u109D])"
)

FEATURED_BIOS: dict[int, tuple[str, str]] = {
    16: (
        "Mogok Sayadaw (Venerable U Vimala)",
        "Revered Myanmar Vipassana master renowned for teaching Dependent Origination (Paṭiccasamuppāda) and cittānupassanā (contemplation of the mind).",
    ),
    42: (
        "Theinn Gu Sayadaw (Venerable U Okkattha)",
        "Forest meditation master whose direct, practical Vipassana retreats emphasize continuous mindfulness of bodily sensations and impermanence.",
    ),
    40: (
        "Pa-Auk Tawya Sayadaw (Bhaddanta Āciṇṇa)",
        "Abbot of Pa-Auk Tawya Monastery, widely known for systematic instruction in Samatha (jhāna) and Vipassana grounded in the Pāli Canon and Visuddhimagga.",
    ),
    53: (
        "Mahabodhi Myaing Sayadaw (Ashin Ñeyyadhamma)",
        "Renowned forest monk (Vanavāsī) celebrated for poetic Dhamma discourses on renunciation, stillness, and insight into nature and mind.",
    ),
    61: (
        "Sayadaw U Jotika (Mahāmyaing Tawya)",
        "Contemporary Myanmar meditation teacher and author beloved for lucid, compassionate talks on everyday mindfulness, relationships, and emotional freedom.",
    ),
    8: (
        "Dr. Nandamālābhivaṁsa (Rector Sayadaw)",
        "Former Rector of the International Theravāda Buddhist Missionary University (ITBMU), acclaimed for rigorous Abhidhamma, Sutta, and Pāli scholarship.",
    ),
    55: (
        "Taungtan Thathana Pyu Sayadaw (U Uttamasāra)",
        "Missionary monk venerated for lifelong service establishing monasteries and sharing clear, approachable Dhamma across Myanmar's highland communities.",
    ),
    1307: (
        "Dr. Mehm Tin Mon",
        "Prominent Myanmar lay scholar and professor known internationally for clear English expositions of Theravāda Abhidhamma, Vipassana, and karma.",
    ),
    43: (
        "Ashin Candimā (Aung Lan)",
        "Vipassana teacher from Aung Lan known for structured meditation courses on contemplation of feelings, mind states, and Dependent Origination.",
    ),
}


def strip_myanmar_combining_spaces(text: str) -> str:
    prev = None
    cur = text
    while cur != prev:
        prev = cur
        cur = MYANMAR_COMBINING_SPACE_RE.sub(r"\1\2", cur)
    return cur


def clean_unicode_in_db(conn: sqlite3.Connection, dry_run: bool) -> dict[str, int]:
    stats = {"media": 0, "collections": 0, "teachers": 0, "merged_teacher_904": 0}

    for table, col in (("media", "title"), ("media", "title_myanmar"), ("collections", "name"), ("teachers", "name")):
        rows = conn.execute(f"SELECT id, {col} FROM {table} WHERE {col} IS NOT NULL AND {col} != ''").fetchall()
        for row_id, value in rows:
            cleaned = strip_myanmar_combining_spaces(value)
            if cleaned != value:
                stats[table] += 1
                if not dry_run:
                    if table == "teachers" and col == "name":
                        existing = conn.execute("SELECT id FROM teachers WHERE name = ? AND id != ?", (cleaned, row_id)).fetchone()
                        if existing:
                            canon_id = existing[0]
                            conn.execute("UPDATE media SET teacher_id = ? WHERE teacher_id = ?", (canon_id, row_id))
                            conn.execute("UPDATE collections SET teacher_id = ? WHERE teacher_id = ?", (canon_id, row_id))
                            conn.execute("DELETE FROM teachers WHERE id = ?", (row_id,))
                            stats["merged_teacher_904"] += 1
                            continue
                    conn.execute(f"UPDATE {table} SET {col} = ? WHERE id = ?", (cleaned, row_id))

    if not dry_run:
        conn.commit()
    return stats


def seed_featured_bios(conn: sqlite3.Connection, dry_run: bool) -> int:
    updated = 0
    for teacher_id, (english_title, bio) in FEATURED_BIOS.items():
        row = conn.execute("SELECT id, name FROM teachers WHERE id = ?", (teacher_id,)).fetchone()
        if not row:
            continue
        if not dry_run:
            conn.execute(
                "UPDATE teachers SET title = COALESCE(NULLIF(title, ''), ?), "
                "description = COALESCE(NULLIF(description, ''), ?) WHERE id = ?",
                (english_title, bio, teacher_id),
            )
        updated += 1
    if not dry_run:
        conn.commit()
    return updated


def validate_https_url(raw: str) -> str | None:
    parsed = urllib.parse.urlparse(raw.strip())
    if parsed.scheme.lower() not in {"http", "https"}:
        return None
    host = (parsed.hostname or "").lower()
    if host not in ALLOWED_HOSTS or parsed.port is not None or parsed.username is not None or parsed.password is not None:
        return None
    return urllib.parse.urlunparse(("https", host, parsed.path, parsed.params, parsed.query, ""))


def probe_media_metadata(media_id: int, url: str, fmt: str, timeout: float = 8.0) -> tuple[int, int | None, str | None]:
    file_size: int | None = None
    duration_text: str | None = None

    req = urllib.request.Request(url, method="HEAD", headers={"User-Agent": "DhammaEchoEnricher/1.0"})
    try:
        with urllib.request.urlopen(req, timeout=timeout) as resp:
            raw_len = resp.headers.get("Content-Length")
            if raw_len and raw_len.isdigit():
                file_size = int(raw_len)
    except (urllib.error.URLError, TimeoutError, ValueError):
        pass

    if fmt in {"mp3", "mp4"} and file_size:
        try:
            proc = subprocess.run(
                [
                    "ffprobe", "-v", "error",
                    "-show_entries", "format=duration",
                    "-of", "default=noprint_wrappers=1:nokey=1",
                    url,
                ],
                capture_output=True,
                text=True,
                timeout=timeout + 2,
                check=False,
            )
            raw_dur = proc.stdout.strip()
            if proc.returncode == 0 and raw_dur:
                secs = int(round(float(raw_dur)))
                if secs > 0:
                    hrs, rem = divmod(secs, 3600)
                    mins, sc = divmod(rem, 60)
                    duration_text = f"{hrs}:{mins:02d}:{sc:02d}" if hrs else f"{mins}:{sc:02d}"
        except (FileNotFoundError, subprocess.TimeoutExpired, ValueError):
            pass

    return (media_id, file_size, duration_text)


def rebuild_fts(conn: sqlite3.Connection) -> None:
    conn.execute("DROP TABLE IF EXISTS media_fts")
    conn.execute("DROP VIEW IF EXISTS media_search_view")
    conn.execute(
        "CREATE VIEW media_search_view AS "
        "SELECT m.id AS id, "
        "COALESCE(m.title, '') AS title, "
        "COALESCE(m.title_myanmar, '') AS title_myanmar, "
        "COALESCE(t.name, '') AS teacher_name "
        "FROM media m LEFT JOIN teachers t ON t.id = m.teacher_id"
    )
    conn.execute(
        "CREATE VIRTUAL TABLE media_fts USING fts5("
        "title, title_myanmar, teacher_name, "
        "content='media_search_view', content_rowid='id', "
        "tokenize='unicode61 remove_diacritics 0'"
        ")"
    )
    conn.execute("INSERT INTO media_fts(media_fts) VALUES('rebuild')")
    conn.execute("INSERT INTO media_fts(media_fts) VALUES('optimize')")
    conn.execute("ANALYZE")
    conn.commit()


def main() -> None:
    parser = argparse.ArgumentParser(description="Opt-in resumable enricher & Unicode cleaner for dhamma.db.")
    parser.add_argument("--db", default=str(Path(__file__).resolve().parents[1] / "Resources" / "dhamma.db"))
    parser.add_argument("--clean-unicode", action="store_true", help="Strip spaces before Myanmar combining marks and merge duplicate teachers")
    parser.add_argument("--seed-featured-bios", action="store_true", help="Populate bilingual bios for the 9 featured teachers")
    parser.add_argument("--limit", type=int, default=0, help="Maximum remote metadata probes per run")
    parser.add_argument("--featured-only", action="store_true", help="Only probe talks from featured teachers")
    parser.add_argument("--workers", type=int, default=8, help="Concurrent HTTP probes")
    parser.add_argument("--metadata-json", type=Path, help="Optional JSON file with Myanmar names/bios/durations")
    parser.add_argument("--dry-run", action="store_true", help="Preview candidates without mutating DB")
    args = parser.parse_args()

    conn = sqlite3.connect(args.db)
    dirty = False
    try:
        if args.clean_unicode:
            stats = clean_unicode_in_db(conn, args.dry_run)
            print(f"Unicode cleanup: {stats}")
            dirty = True

        if args.seed_featured_bios:
            count = seed_featured_bios(conn, args.dry_run)
            print(f"Seeded featured teacher bios: {count}")
            dirty = True

        if args.metadata_json:
            payload = json.loads(args.metadata_json.read_text(encoding="utf-8"))
            updated = 0
            for teacher in payload.get("teachers", []):
                if not args.dry_run:
                    conn.execute(
                        "UPDATE teachers SET name_myanmar = COALESCE(?, name_myanmar), "
                        "description = COALESCE(?, description) WHERE id = ?",
                        (teacher.get("name_myanmar"), teacher.get("description"), teacher["id"]),
                    )
                updated += 1
            for item in payload.get("media", []):
                if not args.dry_run:
                    conn.execute(
                        "UPDATE media SET title_myanmar = COALESCE(?, title_myanmar), "
                        "duration = COALESCE(?, duration), file_size = COALESCE(?, file_size) WHERE id = ?",
                        (item.get("title_myanmar"), item.get("duration"), item.get("file_size"), item["id"]),
                    )
                updated += 1
            if not args.dry_run:
                conn.commit()
            print(f"Processed {updated} records from {args.metadata_json}")
            dirty = True

        if args.limit > 0:
            curated_placeholders = ",".join("?" for _ in CURATED_MEDIA_IDS)
            where = ["(file_size IS NULL OR duration IS NULL)", "LOWER(COALESCE(format, '')) IN ('mp3', 'mp4', 'pdf')"]
            params: list[object] = []
            if args.featured_only:
                placeholders = ",".join("?" for _ in FEATURED_TEACHER_IDS)
                where.append(f"(teacher_id IN ({placeholders}) OR id IN ({curated_placeholders}))")
                params.extend(FEATURED_TEACHER_IDS)
                params.extend(CURATED_MEDIA_IDS)
            order_sql = f"CASE WHEN id IN ({curated_placeholders}) THEN 0 ELSE 1 END, id ASC"
            params.extend(CURATED_MEDIA_IDS)
            params.append(args.limit)

            rows = conn.execute(
                f"SELECT id, url, LOWER(COALESCE(format, '')) FROM media WHERE {' AND '.join(where)} ORDER BY {order_sql} LIMIT ?",
                params,
            ).fetchall()
            print(f"Selected {len(rows)} candidate rows for probing (dry_run={args.dry_run})")
            if not args.dry_run and rows:
                tasks = []
                for media_id, raw_url, fmt in rows:
                    safe_url = validate_https_url(raw_url or "")
                    if safe_url:
                        tasks.append((media_id, safe_url, fmt))
                updated_meta = 0
                with concurrent.futures.ThreadPoolExecutor(max_workers=max(1, args.workers)) as pool:
                    futures = [pool.submit(probe_media_metadata, mid, url, fmt) for mid, url, fmt in tasks]
                    for fut in concurrent.futures.as_completed(futures):
                        mid, fsize, dur = fut.result()
                        if fsize is not None or dur is not None:
                            conn.execute(
                                "UPDATE media SET file_size = COALESCE(?, file_size), duration = COALESCE(?, duration) WHERE id = ?",
                                (fsize, dur, mid),
                            )
                            updated_meta += 1
                conn.commit()
                print(f"Updated file_size/duration on {updated_meta} rows.")
                if updated_meta > 0:
                    dirty = True

        if dirty and not args.dry_run:
            rebuild_fts(conn)
            conn.execute("VACUUM")
            print("Rebuilt external-content media_fts and vacuumed DB.")
    finally:
        conn.close()


if __name__ == "__main__":
    main()
