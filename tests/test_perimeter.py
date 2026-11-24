from dataclasses import replace

import polars as pl
import pytest

from ingest import referentials
from ingest.build import perimeter
from ingest.config import Settings
from ingest.referentials import ReferentialError

REFS = referentials.load(Settings().referentials_dir)


def _sites(rows: list[dict]) -> pl.DataFrame:
    defaults = {"site_id": None, "naf": None, "ets_activity_code": None, "eprtr_activity": None,
                "siret_at_site": None, "is_ets": False, "region_code": "32"}  # fmt: skip
    schema = {"site_id": pl.String, "naf": pl.String, "ets_activity_code": pl.Int32,
              "eprtr_activity": pl.String, "siret_at_site": pl.Boolean, "is_ets": pl.Boolean,
              "region_code": pl.String}  # fmt: skip
    return pl.DataFrame([defaults | r for r in rows], schema=schema)


def test_referentials_load_and_are_consistent():
    assert REFS.top50.height == 58
    assert REFS.nace_fuite_carbone.filter(pl.col("level") == "nace4").height == 50
    assert set(REFS.filiere_overrides["filiere"]) <= set(REFS.filiere_rules["filiere"])


@pytest.mark.parametrize(
    ("name", "content", "message"),
    [
        ("top50", "site_id,company,site_label,commune,department,source,note\n"
                  "0000000001,a,b,c,d,e,\n0000000001,a,b,c,d,e,\n", "duplicated"),
        ("filiere_rules", "scheme,code,filiere,note\neprtr,3.c.i,Ciment,\n", "bad eprtr code"),
        ("filiere_overrides", "site_id,filiere,reason\n0000000001,Inconnue,x\n", "not used"),
        ("top50_objectives", "source,scope,emissions_perimeter,base_year,target_2030_central_pct,"
                             "target_2030_ambitious_pct,target_2050_central_pct,"
                             "target_2050_ambitious_pct,levers,note\nhttps://x,a,b,,1,1,1,1,,\n",
         "one row per contract"),
        ("innovation_fund_fr", "acronym,title,topic,sector,start_date,participants,"
                               "expected_avoidance_t,grant_meur,in_country_totals,site_id,note,"
                               "source\nA,t,t,s,2026-13-01,p,1,1,true,,,u\n", "bad value type"),
    ],
)  # fmt: skip
def test_referentials_reject_malformed_tables(tmp_path, name, content, message):
    for path in Settings().referentials_dir.glob("*.csv"):
        (tmp_path / path.name).write_bytes(path.read_bytes())
    (tmp_path / f"{name}.csv").write_text(content, encoding="utf-8")
    with pytest.raises(ReferentialError, match=message):
        referentials.load(tmp_path)


def test_longest_prefix_prefers_the_most_specific_rule():
    rules = pl.DataFrame({"code": ["23", "2351", "235"], "v": ["materials", "cement", "lime"]})
    frame = pl.DataFrame({"c": ["2351", "2352", "2399", "10", None]})
    out = frame.select(perimeter.longest_prefix(pl.col("c"), rules, "v").alias("v"))["v"]
    assert out.to_list() == ["cement", "lime", "materials", None, None]


def test_filiere_priority_and_industrial_flag():
    sites = _sites([
        {"site_id": "lime", "naf": "23.52Z", "ets_activity_code": 29},  # NACE beats ETS 29
        {"site_id": "hq", "naf": "70.10Z", "ets_activity_code": 31, "siret_at_site": False},
        {"site_id": "sugar", "naf": "46.11Z", "ets_activity_code": 20,
         "eprtr_activity": "8.(b).(ii)"},
        {"site_id": "cement", "eprtr_activity": "3.(c).(iii)"},  # 3.c.iii is not 3.c.i
        {"site_id": "power", "naf": "35.11Z", "ets_activity_code": 20},
        {"site_id": "h2", "naf": "35.30Z", "ets_activity_code": 43},
        {"site_id": "datacenter", "naf": "63.11Z", "ets_activity_code": 20},
        {"site_id": "battery", "naf": "27.20Z", "ets_activity_code": 20},
        {"site_id": "0007402241", "naf": "23.51Z", "ets_activity_code": 34},  # override
    ])  # fmt: skip
    out = {
        r["site_id"]: r for r in perimeter.add_classifications(sites, REFS).iter_rows(named=True)
    }
    assert out["lime"]["filiere"] == "Chaux" and out["lime"]["filiere_conflict"]
    assert (out["hq"]["filiere"], out["hq"]["filiere_rule"]) == ("Verre", "ets_activity")
    assert (out["sugar"]["filiere"], out["sugar"]["filiere_rule"]) == ("Agroalimentaire", "eprtr")
    assert out["sugar"]["is_industrial"] and out["hq"]["is_industrial"]
    assert out["cement"]["filiere"] == "Autre" and not out["cement"]["is_industrial"]
    assert out["power"]["filiere"] == "Énergie" and not out["power"]["is_industrial"]
    assert out["h2"]["filiere"] == "Chimie" and out["h2"]["is_industrial"]
    assert out["datacenter"]["filiere"] == "Autre" and not out["datacenter"]["is_industrial"]
    assert out["battery"]["filiere"] == "Autre" and out["battery"]["is_industrial"]
    assert out["0007402241"]["filiere"] == "Plâtre"
    assert out["0007402241"]["filiere_rule"] == "override"
    assert out["power"]["inventory_sector"] == "Energie"


def test_carbon_leakage_is_null_when_only_some_products_are_listed():
    sites = _sites([{"site_id": "steel", "naf": "24.10Z"}, {"site_id": "dairy", "naf": "10.51A"},
                    {"site_id": "bakery", "naf": "10.71C"}, {"site_id": "unknown"}])  # fmt: skip
    out = perimeter.add_classifications(sites, REFS)["carbon_leakage"].to_list()
    assert out == [True, None, False, None]


def _classified(rows: list[dict]) -> pl.DataFrame:
    base = {"site_id": None, "region_code": "32", "is_ets": True, "is_industrial": True,
            "ref_emissions_t": None, "last_emission_year": None}  # fmt: skip
    frame = pl.DataFrame([base | r for r in rows], schema_overrides={
        "ref_emissions_t": pl.Float64, "last_emission_year": pl.Int32})  # fmt: skip
    active = (pl.col("ref_emissions_t") > 0).fill_null(False)
    return frame.with_columns(
        pl.lit(2025, dtype=pl.Int32).alias("ref_year"),
        active.alias("active"),
        pl.coalesce("last_emission_year", pl.when(active).then(2025)).alias("last_emission_year"),
    )


def test_regional_top_is_proportional_to_the_reference_region():
    settings = replace(Settings(), top_regional_ref_region="32", top_regional_ref_size=2)
    rows = [
        {"site_id": f"a{i}", "region_code": "32", "ref_emissions_t": 10.0 + i} for i in range(4)
    ]
    rows += [{"site_id": f"b{i}", "region_code": "11", "ref_emissions_t": 5.0} for i in range(8)]
    rows += [{"site_id": "c0", "region_code": "94", "ref_emissions_t": 5.0}]
    sizes = perimeter.regional_top_sizes(_classified(rows), settings)
    assert sizes == {"32": 2, "11": 4, "94": 1}  # at least one


def test_perimeter_rules():
    settings = replace(Settings(), top_regional_ref_size=2)
    sites = _classified([
        {"site_id": "0007000956", "ref_emissions_t": 1.0},  # TOP 50 even if small
        {"site_id": "big", "ref_emissions_t": 100.0},
        {"site_id": "second", "ref_emissions_t": 90.0},
        {"site_id": "third", "ref_emissions_t": 80.0, "last_emission_year": 2025},
        {"site_id": "irep", "ref_emissions_t": 50.0, "is_ets": False},
        {"site_id": "closed", "last_emission_year": 2022},  # within the 5-year window
        {"site_id": "old", "last_emission_year": 2019},
        {"site_id": "power", "ref_emissions_t": 500.0, "is_industrial": False},
    ])  # fmt: skip
    out = dict(perimeter.add_perimeter(sites, REFS, settings)
               .select("site_id", "perimeter").iter_rows())  # fmt: skip
    assert out["0007000956"] == perimeter.TOP50
    # 5 active industrial sites in the reference region -> N = 2: "big" and "second";
    # the TOP 50 site counts in the ranking only through its own (small) emissions.
    assert out["big"] == out["second"] == perimeter.TOP_REGIONAL
    assert out["third"] == perimeter.ETS and out["irep"] == perimeter.NON_ETS
    assert out["closed"] == perimeter.ETS
    assert out["old"] is None and out["power"] is None


def test_series_reference_emissions_and_base_sites():
    sites = pl.DataFrame({"site_id": ["e", "i"], "is_ets": [True, False]})
    emissions = pl.DataFrame({
        "site_id": ["e", "e", "e", "i", "i", "i"],
        "source": ["eu_ets", "eu_ets", "irep_co2_total", "irep_co2_total", "irep_co2_total",
                   "irep_co2_fossil"],
        "source_id": ["1", "2", "e", "i", "i", "i"],
        "year": [2025, 2025, 2025, 2024, 2025, 2025],
        "value_t": [10.0, 5.0, 99.0, 40.0, None, 30.0],
        "status": ["verified", "verified", "declared", "declared", "below_threshold", "declared"],
    })  # fmt: skip
    series = perimeter.site_series(sites, emissions)
    assert series.filter(pl.col("site_id") == "e")["value_t"].to_list() == [15.0]
    ref = perimeter.add_reference_emissions(sites, series)
    by_id = {r["site_id"]: r for r in ref.iter_rows(named=True)}
    assert by_id["e"]["ref_emissions_t"] == 15.0 and by_id["e"]["active"]
    assert by_id["i"]["ref_emissions_t"] is None and not by_id["i"]["active"]
    assert by_id["i"]["last_emission_year"] == 2024 and by_id["i"]["ges_source"] == "irep_co2_total"
