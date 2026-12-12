"""Kết nối PostgreSQL + migration schema catalog (ADR-0006).

Migration: file SQL trong services/estimator/migrations/NNNN_*.sql, chạy theo thứ tự tên, mỗi file 1 transaction,
ghi vào <schema>._migrations. Không sửa file đã chạy, thêm file mới.
"""

from __future__ import annotations

import re
from pathlib import Path

import psycopg

MIGRATIONS_DIR = Path(__file__).resolve().parents[2] / "migrations"
_SCHEMA_RE = re.compile(r"^[a-z_][a-z0-9_]*$")


def connect(url: str) -> psycopg.Connection:
    return psycopg.connect(url, autocommit=False)


def migrate(conn: psycopg.Connection, schema: str = "catalog") -> list[str]:
    if not _SCHEMA_RE.match(schema):
        raise ValueError(f"Tên schema không hợp lệ: {schema}")
    with conn.transaction():
        conn.execute(f"CREATE SCHEMA IF NOT EXISTS {schema}")
        conn.execute(
            f"CREATE TABLE IF NOT EXISTS {schema}._migrations "
            "(name text PRIMARY KEY, run_at timestamptz NOT NULL DEFAULT now())"
        )
    done = {r[0] for r in conn.execute(f"SELECT name FROM {schema}._migrations").fetchall()}
    ran = []
    for f in sorted(MIGRATIONS_DIR.glob("*.sql")):
        if f.stem in done:
            continue
        with conn.transaction():
            conn.execute(f.read_text(encoding="utf-8").replace("{schema}", schema))
            conn.execute(f"INSERT INTO {schema}._migrations (name) VALUES (%s)", (f.stem,))
        ran.append(f.stem)
    conn.commit()
    return ran
