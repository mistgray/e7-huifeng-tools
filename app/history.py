from contextlib import closing
from dataclasses import dataclass
from datetime import datetime
import sqlite3

import numpy as np

from bot.items import BOOKMARK_AMOUNT, BOOKMARK_PRICE, MEDAL_AMOUNT, MEDAL_PRICE
from bot.luck import P_BK, P_MD


PAGE_SIZE = 10
RECENT_CHOICES = (200, 500, 1000)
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
        skystones INTEGER NOT NULL CHECK(skystones >= 0),
        stats_json TEXT NOT NULL DEFAULT '{}'
    )
"""

INSERT_RUN = """
    INSERT INTO simulated_runs
        (run_id, ended_at, status, target, refreshes, bookmarks, medals, skystones, stats_json)
    VALUES (:run_id, :ended_at, :status, :target, :refreshes, :bookmarks, :medals, :skystones, :stats_json)
    ON CONFLICT(run_id) DO NOTHING
"""


def display_record(run):
    ended = datetime.fromisoformat(run["ended_at"]).astimezone()
    time_format = "%m月%d日 %H:%M" if ended.year == datetime.now().year else "%Y年%m月%d日 %H:%M"
    bookmarks = run["bookmarks"] // BOOKMARK_AMOUNT
    medals = run["medals"] // MEDAL_AMOUNT
    return {
        "label": "模拟刷取",
        "mode": "simulation",
        "sort_at": ended.timestamp(),
        "time": ended.strftime(time_format),
        "status": END_STATUS[run["status"]],
        "target": run["target"],
        "refreshes": run["refreshes"],
        "bookmarks": bookmarks,
        "medals": medals,
        "gold": bookmarks * BOOKMARK_PRICE + medals * MEDAL_PRICE,
        "skystones": run["skystones"],
        "sample": False,
    }


class SimulationProgress:
    """Sample in batches while keeping positions for the longest recent window."""

    def __init__(self, generator=None):
        self.generator = generator if generator is not None else np.random.default_rng()
        self.refreshes = 0
        self.counts = {"bookmarks": 0, "medals": 0}
        self.hits = {"bookmarks": [], "medals": []}

    def advance(self, refreshes):
        start = max(self.refreshes, refreshes - RECENT_CHOICES[-1])
        cutoff = max(0, refreshes - RECENT_CHOICES[-1])
        for key, probability in (("bookmarks", P_BK), ("medals", P_MD)):
            skipped = self.generator.binomial(start - self.refreshes, probability)
            recent = np.flatnonzero(self.generator.random(refreshes - start) < probability).tolist()
            self.counts[key] += int(skipped) + len(recent)
            self.hits[key] = [index for index in self.hits[key] if index >= cutoff]
            self.hits[key].extend(start + index for index in recent)
        self.refreshes = refreshes

    def recent_hits(self):
        return {"start": max(0, self.refreshes - RECENT_CHOICES[-1]), **self.hits}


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
            # Serialize the one-time addition of per-refresh data with writes.
            database.execute("BEGIN IMMEDIATE")
            database.execute(CREATE_RUNS)
            columns = {row[1] for row in database.execute("PRAGMA table_info(simulated_runs)")}
            if "stats_json" not in columns:
                database.execute("ALTER TABLE simulated_runs ADD COLUMN stats_json TEXT NOT NULL DEFAULT '{}'")
            if new_runs:
                database.executemany(INSERT_RUN, ({"stats_json": "{}", **run} for run in new_runs))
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
