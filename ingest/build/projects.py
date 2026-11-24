"""Public projects attached to sites: EU Innovation Fund grants and TOP 50 contract targets.

Both come from hand-made referentials (referentiels/innovation_fund_fr.csv,
top50_objectives.csv). A contract target applies to the contract scope, sometimes several
sites (`objective_scope`): it is repeated on each of them, never split.
"""

from __future__ import annotations

import polars as pl

from ..referentials import Referentials

OBJECTIVE_COLUMNS = [
    "base_year", "target_2030_central_pct", "target_2030_ambitious_pct",
    "target_2050_central_pct", "target_2050_ambitious_pct",
]  # fmt: skip


def site_columns(refs: Referentials) -> pl.DataFrame:
    """Per site: Innovation Fund projects and TOP 50 contract targets."""
    fund = (
        refs.innovation_fund.filter(pl.col("site_id").is_not_null())
        .group_by("site_id")
        .agg(
            pl.col("acronym").sort().str.join("; ").alias("if_projects"),
            pl.col("grant_meur").sum().alias("if_grant_meur"),
            pl.col("expected_avoidance_t").sum().alias("if_expected_avoidance_t"),
        )
    )
    targets = (
        refs.top50.select("site_id", "source")
        .join(
            refs.top50_objectives.select(
                "source", pl.col("scope").alias("objective_scope"), *OBJECTIVE_COLUMNS
            ),
            on="source",
        )
        .rename({"source": "contract"})
    )
    return targets.join(fund, on="site_id", how="full", coalesce=True)
