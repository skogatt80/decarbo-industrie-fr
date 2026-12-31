"""The sample used by `dbt build` in the CI must keep covering every case of the models."""

import polars as pl

from ingest.build.perimeter import PERIMETERS
from ingest.config import PROJECT_ROOT

SAMPLE = PROJECT_ROOT / "dbt" / "sample" / "curated"


def test_sample_covers_every_perimeter_and_series():
    sites = pl.read_parquet(SAMPLE / "sites.parquet")
    assert set(PERIMETERS) | {None} == set(sites["perimeter"].to_list())
    assert set(sites["is_ets"].to_list()) == set(sites["active"].to_list()) == {True, False}


def test_sample_rows_belong_to_sampled_sites():
    ids = set(pl.read_parquet(SAMPLE / "sites.parquet")["site_id"].to_list())
    for table in ("base_sites", "emissions", "allocations"):
        assert set(pl.read_parquet(SAMPLE / f"{table}.parquet")["site_id"].to_list()) <= ids
