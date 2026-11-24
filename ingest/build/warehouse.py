"""Write curated tables to Parquet and to a self-contained DuckDB file."""

from __future__ import annotations

import logging
from pathlib import Path

import duckdb
import polars as pl

from ..config import Settings

log = logging.getLogger(__name__)


def write(tables: dict[str, pl.DataFrame], settings: Settings) -> Path:
    settings.curated_dir.mkdir(parents=True, exist_ok=True)
    for name, frame in tables.items():
        frame.write_parquet(settings.curated_dir / f"{name}.parquet")
    tmp = settings.warehouse_path.with_name(settings.warehouse_path.name + ".tmp")
    tmp.unlink(missing_ok=True)
    con = duckdb.connect(str(tmp))
    try:
        for name in tables:
            path = (settings.curated_dir / f"{name}.parquet").as_posix().replace("'", "''")
            con.execute(f"CREATE TABLE {name} AS SELECT * FROM read_parquet('{path}')")
    finally:
        con.close()
    tmp.replace(settings.warehouse_path)
    log.info("wrote %s tables to %s", len(tables), settings.curated_dir)
    return settings.warehouse_path


def read(settings: Settings) -> dict[str, pl.DataFrame]:
    """Load every curated Parquet table."""
    return {p.stem: pl.read_parquet(p) for p in sorted(settings.curated_dir.glob("*.parquet"))}
