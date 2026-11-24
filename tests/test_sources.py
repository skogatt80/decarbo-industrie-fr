from datetime import date

import httpx
import polars as pl
import pytest

from ingest.http import Http, SourceUnavailable
from ingest.sources import ademe_aides, eu_registry, georisques, irep, sirene

from . import factories


# --- EU registry ------------------------------------------------------------------------
def test_find_latest_workbook_picks_most_recent_year():
    page = (
        '<a href="/document/download/aaa_en?filename=verified_emissions_2024_en.xlsx">2024</a>'
        "<a href='/document/download/bbb_en?filename=verified_emissions_2025_en.xlsx&amp;x=1'>"
        '<a href="/document/download/ccc_en?filename=compliance_2025_code_en.xlsx">c</a>'
    )
    year, url = eu_registry.find_latest_workbook(page)
    assert year == 2025
    assert url == (
        "https://climate.ec.europa.eu/document/download/bbb_en"
        "?filename=verified_emissions_2025_en.xlsx&x=1"
    )
    assert eu_registry.find_latest_workbook("<html></html>") is None


@pytest.mark.parametrize(
    ("value", "expected"),
    [(5362700, (5362700.0, "reported")), ("n/a", (None, "n/a")),
     ("Excluded", (None, "excluded")), (None, (None, "missing")), ("abc", (None, "unknown"))],
)  # fmt: skip
def test_parse_value(value, expected):
    assert eu_registry.parse_value(value) == expected


def test_parse_closure():
    assert eu_registry.parse_closure("OPEN") is None
    assert eu_registry.parse_closure("09-SEP-20") == date(2020, 9, 9)
    assert eu_registry.parse_closure("01-JUL-2024") == date(2024, 7, 1)
    assert eu_registry.parse_closure("garbage") is None


def test_parse_workbook(tmp_path):
    path = factories.make_eu_workbook(tmp_path / "ve.xlsx")
    installations, annual = eu_registry.parse_workbook(path, "FR")

    assert installations.height == 7  # German row filtered out
    am = installations.filter(pl.col("installation_id") == "956").row(0, named=True)
    assert am["aiot"] == "0007000956"
    assert am["activity_label"] == "Production of pig iron or steel"
    assert am["is_open"] and am["closure_date"] is None
    excluded = installations.filter(pl.col("installation_id") == "300").row(0, named=True)
    assert not excluded["is_open"]
    assert excluded["closure_date"] == date(2020, 9, 9)
    assert installations.filter(pl.col("installation_id") == "999")["aiot"].item() is None

    am_years = annual.filter(pl.col("installation_id") == "956").sort("year")
    assert am_years["year"].to_list() == [2008, 2024, 2025]  # 'ALLOCATION2008' has no '_'
    row_2025 = am_years.filter(pl.col("year") == 2025).row(0, named=True)
    assert row_2025["verified_t"] == 5362700
    assert row_2025["allocation_t"] == 6569630
    assert row_2025["allocation_reserve_t"] == 0
    statuses = annual.filter(pl.col("installation_id") == "300")["verified_status"].to_list()
    assert statuses == ["excluded", "excluded"]


def test_parse_workbook_requires_header(tmp_path):
    import openpyxl

    workbook = openpyxl.Workbook()
    workbook.active.title = "data"
    workbook.active.append(["nothing here"])
    workbook.save(tmp_path / "bad.xlsx")
    with pytest.raises(ValueError, match="header row"):
        eu_registry.parse_workbook(tmp_path / "bad.xlsx")


# --- IREP -------------------------------------------------------------------------------
def test_co2_kind():
    assert irep.co2_kind(factories.CO2_TOTAL) == "total"
    assert irep.co2_kind(factories.CO2_FOSSIL) == "fossil"
    assert irep.co2_kind("Dioxyde de carbone (CO2) d'origine biomasse") == "biomass"
    assert irep.co2_kind("Monoxyde de carbone (CO)") is None


def test_parse_archive(tmp_path):
    path = factories.make_irep_zip(tmp_path / "2024.zip", 2024)
    establishments, co2 = irep.parse_archive(path, 2024)

    assert establishments.height == 4
    am = establishments.filter(pl.col("aiot") == "0007000956").row(0, named=True)
    assert am["siret"] == "56209442500468"
    assert am["department"] == "59" and am["region_code"] == "32"
    versalis = establishments.filter(pl.col("aiot") == "0007000794").row(0, named=True)
    assert versalis["address"] == "Route; du Port"  # quoted separator kept in the field
    old = establishments.filter(pl.col("aiot") == "0006101975").row(0, named=True)
    assert 2.2 < old["lon"] < 2.5 and 48.7 < old["lat"] < 49.0  # reprojected from 27572

    total = co2.filter((pl.col("aiot") == "0007000956") & (pl.col("kind") == "total"))
    assert total["value_t"].item() == pytest.approx(5_995_000)
    assert co2.filter(pl.col("aiot") == "0007000956").height == 2  # methane ignored
    below = co2.filter(pl.col("aiot") == "0006101975").row(0, named=True)
    assert below["value_t"] is None and below["below_threshold"]
    assert co2.filter(pl.col("aiot") == "0005100001").is_empty()  # water, not air


def test_parse_co2_sums_duplicates_and_prefers_numbers():
    rows = [
        dict(zip(factories.IREP_EMI_HEADER, r, strict=True))
        for r in [
            factories._emission("0000000001", 2024, "Air", factories.CO2_TOTAL, "1000000"),
            factories._emission("0000000001", 2024, "Air", factories.CO2_TOTAL, "2000000"),
            factories._emission("0000000002", 2024, "Air", factories.CO2_TOTAL, "< seuil"),
            factories._emission("0000000002", 2024, "Air", factories.CO2_TOTAL, "3000000"),
        ]
    ]
    co2 = irep.parse_co2(rows).sort("aiot")
    assert co2["value_t"].to_list() == [3000.0, 3000.0]
    assert co2["below_threshold"].to_list() == [False, False]


def test_irep_load_skips_missing_years(settings):
    def handler(request: httpx.Request) -> httpx.Response:
        if request.url.path.endswith("/2024.zip"):
            return httpx.Response(200, content=archive.read_bytes())
        return httpx.Response(404)

    settings.raw_dir.parent.mkdir(parents=True, exist_ok=True)
    archive = factories.make_irep_zip(settings.raw_dir.parent / "src.zip", 2024)
    with Http(settings, httpx.MockTransport(handler)) as http:
        establishments, co2, detail = irep.load(http, (2023, 2024))
    assert establishments["year"].unique().to_list() == [2024]
    assert "missing [2023]" in detail


# --- Géorisques ---------------------------------------------------------------------------
GEORISQUES_RECORD = {
    "raisonSociale": "ARCELORMITTAL FRANCE Mardyck", "adresse1": "Rue A", "adresse2": None,
    "adresse3": "CS 1", "codePostal": "59279", "codeInsee": "59183", "commune": "Dunkerque",
    "codeNaf": "24", "longitude": 2.25, "latitude": 51.02, "industrie": True,
    "prioriteNationale": False, "statutSeveso": "Seveso seuil haut", "ied": True,
    "etatActivite": "En fonctionnement", "codeAIOT": "0007000955", "siret": "56209442500500",
    "serviceAIOT": "DREAL HdF", "regime": "Autorisation", "date_maj": "2026-08-31/17-44-53",
}  # fmt: skip


def test_parse_georisques_record():
    record = georisques.parse_record(GEORISQUES_RECORD)
    assert record["aiot"] == "0007000955"
    assert record["siret"] == "56209442500500"
    assert record["address"] == "Rue A, CS 1"
    assert record["ied"] is True and record["lon"] == 2.25


def test_georisques_lookup_keeps_exact_matches_only(settings):
    def handler(request: httpx.Request) -> httpx.Response:
        code = request.url.params["codeAIOT"]
        if code == "0007000955":
            return httpx.Response(200, json={"data": [GEORISQUES_RECORD]})
        if code == "0000000002":  # API answers with another installation
            return httpx.Response(200, json={"data": [GEORISQUES_RECORD]})
        return httpx.Response(200, json={"data": []})

    with Http(settings, httpx.MockTransport(handler)) as http:
        found, detail = georisques.lookup(http, ["0007000955", "0000000002", "0000000003", None])
    assert found["aiot"].to_list() == ["0007000955"]
    assert detail == "1/3 AIOT codes found"


def test_georisques_asks_for_uncompressed_answers(settings):
    # The real API drops the connection when a compressed answer is requested.
    def handler(request: httpx.Request) -> httpx.Response:
        if request.headers.get("accept-encoding") != "identity":
            raise httpx.RemoteProtocolError("Server disconnected without sending a response.")
        return httpx.Response(200, json={"data": [GEORISQUES_RECORD]})

    with Http(settings, httpx.MockTransport(handler)) as http:
        found, _ = georisques.lookup(http, ["0007000955"])
    assert found.height == 1


def test_georisques_gives_up_early_when_api_is_down(settings):
    calls = []

    def handler(request: httpx.Request) -> httpx.Response:
        calls.append(request.url)
        return httpx.Response(503)

    codes = [f"{n:010d}" for n in range(1, 201)]
    with (
        Http(settings, httpx.MockTransport(handler)) as http,
        pytest.raises(SourceUnavailable, match="first 20"),
    ):
        georisques.lookup(http, codes)
    # 20 failed codes (+ the ones already in flight), not 200 codes x retries
    assert len(calls) < 30 * settings.max_tries


# --- SIRENE -------------------------------------------------------------------------------
def test_keep_establishment_drops_the_rest_of_the_answer():
    answer = factories.sirene_answer("56209442500468")
    kept = sirene.keep_establishment(answer, "56209442500468")
    assert set(kept) == {"etablissement", "nom_complet"}
    assert "dirigeants" not in str(kept)
    # a SIRET of another establishment of the same company is not a match
    assert sirene.keep_establishment(answer, "56209442500017") == {}
    assert sirene.keep_establishment(factories.sirene_answer("none"), "none") == {}


def test_parse_establishment():
    kept = sirene.keep_establishment(factories.sirene_answer("55214685400195"), "55214685400195")
    row = sirene.parse_establishment("55214685400195", kept)
    assert row["naf"] == "20.14Z" and row["naf25"] == "20.14Y" and row["employee_band"] == "32"
    assert row["lon"] is None and row["lat"] is None and row["employee_band_year"] is None
    assert row["company_name"] == "COMPANY 552146854"
    assert sirene.parse_establishment("x", {}) is None


def test_sirene_fetch_caches_each_siret(settings):
    calls = []

    def handler(request: httpx.Request) -> httpx.Response:
        calls.append(request.url.params["q"])
        return httpx.Response(200, json=factories.sirene_answer(request.url.params["q"]))

    with Http(settings, httpx.MockTransport(handler)) as http:
        frame, detail = sirene.fetch(http, ["56209442500468", None, "11111111111111"])
        sirene.fetch(http, ["56209442500468"])
    assert detail == "1/2 SIRET found" and frame.columns == list(sirene.SCHEMA)
    am = frame.row(0, named=True)
    assert am["employee_band"] == "51" and am["employee_band_year"] == 2024
    assert am["lon"] == pytest.approx(2.2935632844)
    assert sorted(calls) == ["11111111111111", "56209442500468"]  # second call served by cache
    cached = (settings.raw_dir / "sirene" / "siret" / "56209442500468.json").read_text("utf-8")
    assert "dirigeants" not in cached and "Jane" not in cached


# --- ADEME --------------------------------------------------------------------------------
def test_parse_ademe(tmp_path):
    path = tmp_path / "aides.csv"
    path.write_text(factories.ADEME_CSV, encoding="utf-8")
    aids = ademe_aides.parse(path)
    assert aids.columns == list(ademe_aides.SCHEMA)
    first = aids.row(0, named=True)
    assert first["siret"] == "56209442500468" and first["siren"] == "562094425"
    assert first["agreement_ref"] == "2301D0145"
    assert first["amount_eur"] == pytest.approx(1000000.5)
    assert first["purpose"] == "Biomasse, chaudière"
    assert aids["agreement_date"].to_list()[2] is None  # bad date -> null, not a crash
    assert aids["siret"].to_list()[2] is None
    assert aids["amount_eur"].to_list()[2] is None
