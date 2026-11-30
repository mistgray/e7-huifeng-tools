from contextlib import closing
from dataclasses import dataclass
from datetime import datetime
import sqlite3


PAGE_SIZE = 50
TOTAL_FIELDS = ("runs", "refreshes", "bookmarks", "medals", "skystones")
END_STATUS = {"completed": "已完成", "stopped": "已停止"}

CREATE_RUNS = """
    CREATE TABLE IF NOT EXISTS simulated_runs (
        id INTEGER PRIMARY KEY,
        run_id TEXT NOT NULL UNIQUE,
        ended_at TEXT NOT NULL,
        status TEXT NOT NULL CHECK(status IN ('completed', 'stopped')),
        target INTEGER NOT NULL CHECK(target > 0),
        refreshes INTEGER NOT NULL CHECK(refreshes BETWEEN 0 AND target),
        bookmarks INTEGER NOT NULL CHECK(bookmarks >= 0),
        medals INTEGER NOT NULL CHECK(medals >= 0),
        skystones INTEGER NOT NULL CHECK(skystones >= 0)
    )
"""

INSERT_RUN = """
    INSERT INTO simulated_runs
        (run_id, ended_at, status, target, refreshes, bookmarks, medals, skystones)
    VALUES (:run_id, :ended_at, :status, :target, :refreshes, :bookmarks, :medals, :skystones)
    ON CONFLICT(run_id) DO NOTHING
"""


def display_record(run):
    ended = datetime.fromisoformat(run["ended_at"]).astimezone()
    time_format = "%m月%d日 %H:%M" if ended.year == datetime.now().year else "%Y年%m月%d日 %H:%M"
    return {
        "label": "模拟刷取",
        "mode": "simulation",
        "sort_at": ended.timestamp(),
        "time": ended.strftime(time_format),
        "status": END_STATUS[run["status"]],
        "target": run["target"],
        "refreshes": run["refreshes"],
        "bookmarks": run["bookmarks"],
        "medals": run["medals"],
        "skystones": run["skystones"],
        "sample": False,
    }


@dataclass
class HistoryPage:
    rows: list
    latest: dict
    summary: dict
    page: int
    page_count: int


class DemoHistoryStore:
    """Portable SQLite store for completed and stopped simulations."""

    def __init__(self, path):
        self.path = path

    def load_page(self, page=0, new_runs=()):
        self.path.parent.mkdir(parents=True, exist_ok=True)
        with closing(sqlite3.connect(str(self.path), timeout=0.8)) as database, database:
            database.row_factory = sqlite3.Row
            database.execute(CREATE_RUNS)

            # Keep the inserts, page and totals on one snapshot.
            database.execute("BEGIN")
            if new_runs:
                database.executemany(INSERT_RUN, new_runs)
            totals = database.execute("""
                SELECT count(*), coalesce(sum(refreshes), 0), coalesce(sum(bookmarks), 0),
                       coalesce(sum(medals), 0), coalesce(sum(skystones), 0)
                FROM simulated_runs
            """).fetchone()
            summary = dict(zip(TOTAL_FIELDS, totals))
            page_count = max(1, (summary["runs"] + PAGE_SIZE - 1) // PAGE_SIZE)
            page = max(0, min(page_count - 1, page))
            rows = database.execute(
                "SELECT * FROM simulated_runs ORDER BY id DESC LIMIT ? OFFSET ?",
                (PAGE_SIZE, page * PAGE_SIZE),
            ).fetchall()
            latest = rows[0] if not page and rows else database.execute(
                "SELECT * FROM simulated_runs ORDER BY id DESC LIMIT 1"
            ).fetchone()
            return HistoryPage(
                rows=[display_record(row) for row in rows],
                latest=display_record(latest) if latest else {},
                summary=summary,
                page=page,
                page_count=page_count,
            )
