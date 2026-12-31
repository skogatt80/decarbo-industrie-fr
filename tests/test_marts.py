from dataclasses import replace

import duckdb
import httpx
import polars as pl
import pytest

from ingest import checks, cli, marts, pipeline


def build_marts(settings, rows: int) -> None:
    settings.data_dir.mkdir(parents=True, exist_ok=True)
    with duckdb.connect(str(settings.marts_path)) as con:
        con.execute(f"CREATE OR REPLACE TABLE dim_site AS SELECT range AS id FROM range({rows})")
        con.execute("CREATE OR REPLACE VIEW stg_sites AS SELECT * FROM dim_site")


def test_export_writes_marts_only_and_can_be_replayed(settings):
    for rows in (3, 3, 2):
        build_marts(settings, rows)
        assert marts.export(settings) == {"dim_site": rows}
        exported = list(settings.export_dir.iterdir())
        assert [p.name for p in exported] == ["dim_site.parquet"]
        assert pl.read_parquet(exported[0]).height == rows


def test_table_failures_name_empty_tables_and_duplicates():
    one = pl.DataFrame({"site_id": ["a"]})
    good = {name: one for name in checks.REQUIRED_TABLES}
    assert checks.table_failures(good) == []
    bad = good | {"sites": pl.concat([one, one]), "emissions": one.clear()}
    assert checks.table_failures(bad) == [
        "table emissions missing or empty",
        "duplicated site_id in sites",
    ]


@pytest.fixture
def sources_down(settings, monkeypatch):
    """The CLI on a temporary folder, with every source answering an error."""
    down = httpx.MockTransport(lambda request: httpx.Response(503))
    run = pipeline.run
    monkeypatch.setattr(pipeline, "run", lambda s, skip: run(s, skip=skip, transport=down))
    # Neither the real data nor the private folder may be read by a test.
    safe = replace(settings, irep_years=(2024,), private_dir=settings.data_dir / "none")
    monkeypatch.setattr(cli.Settings, "from_env", classmethod(lambda cls: safe))


def test_unavailable_sources_stop_a_strict_run_and_the_validation(sources_down, capsys):
    assert cli.main(["all", "--strict"]) == 1
    assert "source eu_ets unavailable" in capsys.readouterr().err
    assert cli.main(["validate"]) == 1
    assert "table sites missing or empty" in capsys.readouterr().err
    # Default behaviour unchanged: degraded mode, exit code 0.
    assert cli.main(["all"]) == 0
