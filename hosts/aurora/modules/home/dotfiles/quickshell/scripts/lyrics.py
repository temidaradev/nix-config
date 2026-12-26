"""Print the synced lyrics Kopuz has cached for a song as JSON: [[seconds, text], ...].

usage: lyrics.py TITLE ARTIST      Reads the database read-only; never goes online.
"""
import json
import pathlib
import sqlite3
import sys

title, artist = sys.argv[1], sys.argv[2]
db = pathlib.Path.home() / ".config/kopuz/kopuz.db"
lines = []
if title and db.exists():
    con = sqlite3.connect(f"{db.as_uri()}?mode=ro", uri=True, timeout=1)
    rows = con.execute(
        "SELECT track_key, artist FROM tracks WHERE title = ? COLLATE NOCASE", (title,)
    ).fetchall()
    # the same title by several artists: the right artist first
    rows.sort(key=lambda r: (r[1] or "").casefold() != artist.casefold())
    if rows and artist and (rows[0][1] or "").casefold() == artist.casefold():
        rows = [r for r in rows if (r[1] or "").casefold() == artist.casefold()]
    for key, _ in rows:
        hit = con.execute(
            "SELECT cache_key FROM lyrics WHERE kind = 'synced' "
            "AND instr(cache_key, ':' || ? || '|') > 0 ORDER BY fetched_at DESC LIMIT 1", (key,)
        ).fetchone()
        if hit:
            lines = con.execute(
                "SELECT start_time, text FROM lyric_lines "
                "WHERE cache_key = ? AND background = 0 ORDER BY start_time, position", hit
            ).fetchall()
            break
print(json.dumps(lines, ensure_ascii=False))
