#!/usr/bin/env python3
"""Export the workout tracker database (Neon PostgreSQL or SQLite) to a versioned JSON bundle.

Usage:
    DATABASE_URL='postgresql://...' python scripts/export_neon.py
    DATABASE_URL='postgresql://...' python scripts/export_neon.py --out seed_export.json
    python scripts/export_neon.py --keep-empty-sessions
"""

from __future__ import annotations

import argparse
import json
import os
import sys
from datetime import datetime, timezone
from pathlib import Path

from sqlalchemy import create_engine
from sqlalchemy.orm import sessionmaker

REPO_ROOT = Path(__file__).resolve().parent.parent
sys.path.insert(0, str(REPO_ROOT))

from db import (  # noqa: E402
    Exercise,
    ExerciseAlias,
    LoggedSet,
    Program,
    ProgramDay,
    ProgramSet,
    Session,
)


def normalize_set_type(raw: str | None) -> str:
    if not raw:
        return "working"
    n = raw.strip().lower().replace(" ", "")
    if n in ("warmup", "warm-up"):
        return "warmup"
    if n == "amrap":
        return "amrap"
    if n in ("dropset", "drop", "ds", "tripleds"):
        return "dropset"
    if n == "failure":
        return "failure"
    return "working"


def to_iso_utc(dt: datetime | None) -> str | None:
    if dt is None:
        return None
    if dt.tzinfo is None:
        dt = dt.replace(tzinfo=timezone.utc)
    return dt.astimezone(timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ")


def export_database(database_url: str, keep_empty_sessions: bool = False) -> dict:
    connect_args = {"connect_timeout": 15} if database_url.startswith("postgres") else {}
    engine = create_engine(
        database_url,
        echo=False,
        pool_pre_ping=True,
        connect_args=connect_args,
    )
    SessionLocal = sessionmaker(bind=engine)
    db = SessionLocal()

    try:
        exercises = db.query(Exercise).order_by(Exercise.id).all()
        aliases = db.query(ExerciseAlias).order_by(ExerciseAlias.id).all()
        programs = db.query(Program).order_by(Program.id).all()
        program_days = db.query(ProgramDay).order_by(ProgramDay.id).all()
        program_sets = db.query(ProgramSet).order_by(ProgramSet.id).all()
        all_sessions = db.query(Session).order_by(Session.id).all()
        logged_sets = db.query(LoggedSet).order_by(LoggedSet.id).all()

        session_ids_with_sets = {ls.session_id for ls in logged_sets}
        if keep_empty_sessions:
            sessions = all_sessions
            dropped_empty = 0
        else:
            sessions = [s for s in all_sessions if s.id in session_ids_with_sets]
            dropped_empty = len(all_sessions) - len(sessions)

        payload = {
            "schema_version": 1,
            "exported_at": to_iso_utc(datetime.now(timezone.utc)),
            "source": "neon" if "neon.tech" in database_url else ("postgres" if database_url.startswith("postgres") else "sqlite"),
            "exercises": [
                {
                    "id": e.id,
                    "name": e.name,
                    "primary_muscle": e.primary_muscle,
                    "equipment": e.equipment,
                    "movement_pattern": e.movement_pattern,
                    "notes": e.notes,
                }
                for e in exercises
            ],
            "exercise_aliases": [
                {
                    "id": a.id,
                    "exercise_id": a.exercise_id,
                    "alias": a.alias.strip().lower(),
                }
                for a in aliases
            ],
            "programs": [
                {
                    "id": p.id,
                    "name": p.name,
                    "source": p.source,
                    "created_at": to_iso_utc(p.created_at),
                }
                for p in programs
            ],
            "program_days": [
                {
                    "id": d.id,
                    "program_id": d.program_id,
                    "week_num": d.week_num,
                    "day_num": d.day_num,
                    "label": d.label or f"Day {d.day_num}",
                }
                for d in program_days
            ],
            "program_sets": [
                {
                    "id": ps.id,
                    "day_id": ps.day_id,
                    "exercise_id": ps.exercise_id,
                    "set_num": ps.set_num,
                    "set_type": normalize_set_type(ps.notes),
                    "target_reps": ps.target_reps,
                    "target_rir": ps.target_rir,
                    "target_pct_1rm": ps.target_pct_1rm,
                    "notes": ps.notes,
                }
                for ps in program_sets
            ],
            "sessions": [
                {
                    "id": s.id,
                    "program_day_id": s.program_day_id,
                    "started_at": to_iso_utc(s.date),
                    "duration_mins": s.duration_mins,
                    "notes": s.notes,
                    "swaps": {},
                }
                for s in sessions
            ],
            "logged_sets": [
                {
                    "id": ls.id,
                    "session_id": ls.session_id,
                    "exercise_id": ls.exercise_id,
                    "program_set_id": ls.program_set_id,
                    "set_num": ls.set_num,
                    "weight_lb": ls.weight_lb,
                    "reps": ls.reps,
                    "rir": ls.rir,
                    "rest_secs": ls.rest_secs,
                    "is_pr": bool(ls.is_pr),
                    "set_type": normalize_set_type(ls.set_type),
                    "logged_at": to_iso_utc(ls.logged_at),
                }
                for ls in logged_sets
            ],
        }

        stats = {
            "exercises": len(exercises),
            "exercise_aliases": len(aliases),
            "programs": len(programs),
            "program_days": len(program_days),
            "program_sets": len(program_sets),
            "sessions_exported": len(sessions),
            "empty_sessions_dropped": dropped_empty,
            "logged_sets": len(logged_sets),
        }
        return payload, stats
    finally:
        db.close()
        engine.dispose()


def main() -> int:
    parser = argparse.ArgumentParser(description="Export workout-tracker DB to JSON for Iron Arcade iOS.")
    parser.add_argument(
        "--out",
        default=str(REPO_ROOT / "seed_export.json"),
        help="Output JSON file path (default: ./seed_export.json)",
    )
    parser.add_argument(
        "--keep-empty-sessions",
        action="store_true",
        help="Include sessions that have 0 logged sets.",
    )
    args = parser.parse_args()

    database_url = os.environ.get("DATABASE_URL")
    if not database_url:
        print("Error: DATABASE_URL environment variable is not set.", file=sys.stderr)
        return 1

    # Normalize legacy postgres:// scheme if present
    if database_url.startswith("postgres://"):
        database_url = database_url.replace("postgres://", "postgresql://", 1)

    payload, stats = export_database(database_url, keep_empty_sessions=args.keep_empty_sessions)

    out_path = Path(args.out)
    out_path.parent.mkdir(parents=True, exist_ok=True)
    out_path.write_text(json.dumps(payload, indent=2), encoding="utf-8")

    print(f"Exported to {out_path} ({out_path.stat().st_size:,} bytes)")
    for k, v in stats.items():
        print(f"  {k}: {v}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
