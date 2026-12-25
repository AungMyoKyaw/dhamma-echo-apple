#!/usr/bin/env python3
"""Adds collection_id index and view-backed external-content FTS5 search table to Resources/dhamma.db."""

import argparse
import sqlite3
from pathlib import Path


def index_catalogue(db_path: Path) -> None:
    if not db_path.is_file():
        raise FileNotFoundError(f"Catalogue DB not found: {db_path}")

    before_bytes = db_path.stat().st_size
    conn = sqlite3.connect(str(db_path))
    try:
        conn.execute("PRAGMA journal_mode = DELETE")
        conn.execute(
            "CREATE INDEX IF NOT EXISTS idx_media_collections_collection_track "
            "ON media_collections(collection_id, track_number)"
        )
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
        conn.execute("VACUUM")

        has_content_table = conn.execute(
            "SELECT EXISTS(SELECT 1 FROM sqlite_master WHERE type='table' AND name='media_fts_content')"
        ).fetchone()[0]
        fts_count = conn.execute("SELECT COUNT(*) FROM media_fts").fetchone()[0]
        plan = conn.execute(
            "EXPLAIN QUERY PLAN "
            "SELECT m.id, COALESCE(mc.track_number, 0) AS track_number "
            "FROM media_collections mc "
            "INNER JOIN media m ON m.id = mc.media_id "
            "WHERE mc.collection_id = 1 "
            "ORDER BY mc.track_number ASC, m.id ASC"
        ).fetchall()
    finally:
        conn.close()

    after_bytes = db_path.stat().st_size
    print(f"Indexed {db_path}: {before_bytes / 1e6:.2f} MB -> {after_bytes / 1e6:.2f} MB")
    print(f"media_fts rows: {fts_count} (media_fts_content exists: {bool(has_content_table)})")
    for row in plan:
        print(f"  EQP: {row}")


def main() -> None:
    parser = argparse.ArgumentParser(description="Index dhamma.db with collection track index and external-content FTS5.")
    parser.add_argument(
        "db_path",
        nargs="?",
        default=str(Path(__file__).resolve().parents[1] / "Resources" / "dhamma.db"),
        help="Path to dhamma.db",
    )
    args = parser.parse_args()
    index_catalogue(Path(args.db_path))


if __name__ == "__main__":
    main()
