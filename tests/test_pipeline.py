"""End-to-end run on synthetic sources served by a mocked network."""

from dataclasses import replace
from datetime import date

import duckdb
import httpx
import polars as pl
import pytest

from ingest import checks, pipeline
from ingest.sources import ademe_aides, eu_registry, georisques, sirene

from . import factories
from .test_sources import GEORISQUES_RECORD

WORKBOOK_URL = (
    "https://climate.ec.europa.eu/document/download/abc_en?filename=verified_emissions_2025_en.xlsx"
)


@pytest.fixture
def network(tmp_path):
    src = tmp_path / "src"
    src.mkdir()
    workbook = factories.make_eu_workbook(src / "ve.xlsx").read_bytes()
    archive = factories.make_irep_zip(src / "2024.zip", 2024).read_bytes()
    page = f'<a href="{WORKBOOK_URL.removeprefix("https://climate.ec.europa.eu")}">2025</a>'

    def handler(request: httpx.Request) -> httpx.Response:
        url = str(request.url)
        if url == eu_registry.PAGE_URL:
            return httpx.Response(200, text=page)
        if url == WORKBOOK_URL:
            return httpx.Response(200, content=workbook)
        if url == "https://files.georisques.fr/irep/2024.zip":
            return httpx.Response(200, content=archive)
        if url.startswith(georisques.API_URL):
            hit = request.url.params["codeAIOT"] == "0007000955"
            return httpx.Response(200, json={"data": [GEORISQUES_RECORD] if hit else []})
        if url.startswith(sirene.API_URL):
            return httpx.Response(200, json=factories.sirene_answer(request.url.params["q"]))
        if url == ademe_aides.RESOURCE_URL:
            return httpx.Response(200, text=factories.ADEME_CSV)
        return httpx.Response(404)

    return httpx.MockTransport(handler)


def test_full_run_builds_consistent_tables(settings, network):
    settings = replace(settings, irep_years=(2023, 2024))
    tables = pipeline.run(settings, transport=network)

    journal = {r["source"]: r["status"] for r in tables["journal"].iter_rows(named=True)}
    assert journal == {"eu_ets": "ok", "irep": "partial", "georisques": "ok", "sirene": "ok",
                       "ademe": "ok"}  # fmt: skip

    sites = tables["sites"]
    assert sorted(sites["site_id"].to_list()) == [
        "0005100001", "0006301117", "0007000794", "0007000955", "0007000956", "eutl-999",
    ]  # fmt: skip
    by_id = {r["site_id"]: r for r in sites.iter_rows(named=True)}

    am = by_id["0007000956"]
    assert am["is_ets"] and am["in_irep"] and am["siret"] == "56209442500468"
    assert am["coord_source"] == "irep" and am["region_code"] == "32"
    assert am["naf"] == "24.10Z" and am["employee_band"] == "51"
    assert am["coord_gap_km"] is None  # no Géorisques point to compare with
    assert am["siret_gap_km"] < 5 and am["siret_at_site"]

    mardyck = by_id["0007000955"]  # ETS only: SIRET and location from Géorisques
    assert not mardyck["in_irep"] and mardyck["in_georisques"]
    assert mardyck["siret"] == "56209442500500" and mardyck["coord_source"] == "georisques"
    assert mardyck["region_code"] == "32" and mardyck["seveso_status"] == "Seveso seuil haut"

    shared = by_id["0006301117"]  # two installations, one permit
    assert shared["n_ets_installations"] == 2 and shared["ets_open"]
    assert shared["ets_closure_date"] is None

    closed = by_id["0005100001"]
    assert not closed["ets_open"] and closed["ets_closure_date"] == date(2020, 9, 9)
    assert by_id["eutl-999"]["aiot"] is None and by_id["eutl-999"]["name"] == "Odd permit site"
    versalis = by_id["0007000794"]
    assert not versalis["is_ets"] and versalis["irep_last_co2_year"] == 2024
    assert versalis["naf"] == "20.14Z"

    emissions = tables["emissions"]
    ets_2025 = emissions.filter((pl.col("source") == "eu_ets") & (pl.col("year") == 2025))
    assert ets_2025.filter(pl.col("site_id") == "0007000956")["value_t"].item() == 5362700
    assert ets_2025.filter(pl.col("site_id") == "0006301117").height == 1
    assert "200132" not in emissions["source_id"].to_list()  # aviation excluded
    excluded = emissions.filter(pl.col("site_id") == "0005100001")
    assert set(excluded["status"]) == {"excluded"}
    below = emissions.filter(pl.col("site_id") == "0006101975")
    assert below.is_empty()  # below-threshold IREP site is not a CO2 emitter: not in universe

    allocations = tables["allocations"]
    am_2025 = allocations.filter((pl.col("site_id") == "0007000956") & (pl.col("year") == 2025))
    assert am_2025["free_allocation_t"].item() == 6569630

    ids = tables["site_identifiers"].filter(pl.col("site_id") == "0007000956")
    aiot_sources = set(ids.filter(pl.col("scheme") == "aiot")["source"])
    assert aiot_sources == {"eu_registry", "irep"}
    assert set(ids["scheme"]) == {"aiot", "eu_ets_installation", "eu_ets_permit", "siret"}

    con = duckdb.connect(str(settings.warehouse_path), read_only=True)
    try:
        assert con.execute("SELECT count(*) FROM sites").fetchone()[0] == 6
    finally:
        con.close()

    assert am["perimeter"] == "TOP 50 national" and am["filiere"] == "Acier et fonte"
    assert am["active"] and am["ref_emissions_t"] == 5362700 and am["carbon_leakage"]
    assert by_id["0005100001"]["perimeter"] is None  # excluded from the EU ETS, no emissions
    base = tables["base_sites"].filter(pl.col("site_id") == "0007000956").row(0, named=True)
    assert base["ges_2025"] == 5362700 and base["ges_source"] == "eu_ets"
    assert "0005100001" not in tables["base_sites"]["site_id"].to_list()

    report = dict(checks.report(tables, region="32"))
    assert report["ETS sites active in 2025"] == "4"
    assert report["ADEME aids to companies owning an industrial site"] == "1 aids, 1 M€"
    assert report["  ... siret"] == "1 aids, 1 M€"

    aid = tables["ademe_aids"].filter(pl.col("siret") == "56209442500468").row(0, named=True)
    assert aid["aid_family"] == "Décarbonation de l'industrie" and aid["lever"] == "Biomasse"
    assert base["n_aids"] == 1 and base["aid_decarb_eur"] == 1000000.5
    assert base["target_2030_central_pct"] == -35  # TOP 50 contract (referentiels)


def test_run_degrades_when_every_source_is_down(settings):
    down = httpx.MockTransport(lambda request: httpx.Response(503))
    tables = pipeline.run(replace(settings, irep_years=(2024,)), transport=down)
    journal = {r["source"]: r["status"] for r in tables["journal"].iter_rows(named=True)}
    assert journal == {"eu_ets": "unavailable", "irep": "unavailable", "georisques": "skipped",
                       "sirene": "skipped", "ademe": "unavailable"}  # fmt: skip
    assert tables["sites"].is_empty()
    assert settings.warehouse_path.exists()


def test_skip_sources(settings, network):
    tables = pipeline.run(
        replace(settings, irep_years=(2024,)),
        skip=frozenset({"georisques", "sirene", "ademe"}),
        transport=network,
    )
    journal = {r["source"]: r["status"] for r in tables["journal"].iter_rows(named=True)}
    assert journal["georisques"] == journal["sirene"] == journal["ademe"] == "skipped"
    assert tables["sites"].filter(pl.col("site_id") == "0007000955")["siret"].item() is None
    with pytest.raises(ValueError):
        pipeline.run(settings, skip=frozenset({"nope"}))
