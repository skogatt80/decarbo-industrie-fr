"""Cut the small public sample used by `dbt build` in the CI from the real curated tables.

Usage (after `uv run decarbo all`): uv run python scripts/make_dbt_sample.py
"""

from __future__ import annotations

from pathlib import Path

import polars as pl

from ingest.config import PROJECT_ROOT, Settings

SAMPLE_DIR = PROJECT_ROOT / "dbt" / "sample" / "curated"
SITES_PER_GROUP = 4
# Only what the dbt models read.
SITE_COLUMNS = [
    "site_id", "name", "commune", "department", "region_code", "filiere", "perimeter", "is_ets",
    "lon", "lat", "ref_year", "ref_emissions_t", "last_emission_year", "active",
]  # fmt: skip


def pick_sites(sites: pl.DataFrame) -> pl.DataFrame:
    """First sites (by code) of every perimeter, EU ETS or not, active or not."""
    groups = ["perimeter", "is_ets", "active"]
    return sites.sort("site_id").group_by(groups, maintain_order=True).head(SITES_PER_GROUP)


def main(source: Path | None = None, target: Path = SAMPLE_DIR) -> None:
    source = source or Settings.from_env().curated_dir
    sites = pick_sites(pl.read_parquet(source / "sites.parquet"))
    ids = sites.select("site_id")
    base = pl.read_parquet(source / "base_sites.parquet")
    tables = {
        "sites": sites.select(SITE_COLUMNS).sort("site_id"),
        "base_sites": base.select("site_id", pl.col(r"^ges_\d{4}$")),
        "emissions": pl.read_parquet(source / "emissions.parquet"),
        "allocations": pl.read_parquet(source / "allocations.parquet"),
    }
    target.mkdir(parents=True, exist_ok=True)
    for name, frame in tables.items():
        cut = frame.join(ids, on="site_id", how="semi")
        cut.write_parquet(target / f"{name}.parquet")
        print(f"{name}: {cut.height} rows")


if __name__ == "__main__":
    main()
