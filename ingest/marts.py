"""Export the dbt marts to Parquet, for tools that should not open the DuckDB file."""

from __future__ import annotations

import duckdb

from .config import Settings


def export(settings: Settings) -> dict[str, int]:
    """Write every mart to `export_dir`; return the row counts.

    Each file is replaced as a whole, so running it again never duplicates a row.
    """
    settings.export_dir.mkdir(parents=True, exist_ok=True)
    rows: dict[str, int] = {}
    # Read only: DuckDB accepts a single writing process, which must stay dbt.
    with duckdb.connect(str(settings.marts_path), read_only=True) as con:
        # Marts are tables, staging and intermediate models are views.
        names = con.execute(
            "SELECT table_name FROM information_schema.tables "
            "WHERE table_type = 'BASE TABLE' ORDER BY table_name"
        ).fetchall()
        for (name,) in names:
            target = settings.export_dir / f"{name}.parquet"
            partial = target.with_suffix(".parquet.tmp")
            path = partial.as_posix().replace("'", "''")
            con.execute(f"COPY (FROM \"{name}\" ORDER BY ALL) TO '{path}' (FORMAT parquet)")
            partial.replace(target)
            rows[name] = con.execute(f'SELECT count(*) FROM "{name}"').fetchone()[0]
    return rows
