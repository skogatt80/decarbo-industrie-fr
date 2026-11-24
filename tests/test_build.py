import polars as pl

from ingest.build.sites import apply_aiot_overrides, attach_sirene
from ingest.sources import sirene


def _sites(**columns):
    base = {"site_id": ["a"], "aiot": ["0000000001"], "siret": ["11111111100011"],
            "siren": ["111111111"], "irep_siret": ["11111111100011"], "icpe_siret": [None],
            "insee_code": ["59183"],
            "irep_lon": [2.25], "irep_lat": [51.02], "icpe_lon": [2.26], "icpe_lat": [51.03],
            "irep_naf": ["24.10Z"]}  # fmt: skip
    base.update(columns)
    types = {c: pl.Float64 for c in ("irep_lon", "irep_lat", "icpe_lon", "icpe_lat")}
    types |= {c: pl.String for c in ("siret", "irep_siret", "icpe_siret", "insee_code")}
    return pl.DataFrame(base, schema_overrides=types)


def _sirene(insee_code, lon, lat):
    row = {"siret": "11111111100011", "naf": "70.10Z", "admin_status": "A",
           "insee_code": insee_code, "lon": lon, "lat": lat}  # fmt: skip
    return pl.DataFrame([row], schema=sirene.SCHEMA)


def test_head_office_siret_is_flagged_and_its_location_ignored():
    paris = _sirene("75108", 2.31, 48.87)
    site = attach_sirene(_sites(), paris).row(0, named=True)
    assert site["siret_at_site"] is False and site["siret_gap_km"] > 200
    assert site["coord_source"] == "irep" and site["coord_gap_km"] < 2
    assert site["naf"] == "70.10Z"  # attributes kept, the flag tells they are the head office's

    no_plant_point = _sites(irep_lon=[None], irep_lat=[None], icpe_lon=[None], icpe_lat=[None])
    site = attach_sirene(no_plant_point, paris).row(0, named=True)
    assert site["siret_at_site"] is False and site["lon"] is None and site["coord_source"] is None


def test_siret_at_site_by_commune_or_distance():
    same_commune_far_point = attach_sirene(_sites(), _sirene("59183", 3.5, 50.0))
    assert same_commune_far_point["siret_at_site"].item() is True
    near_other_commune = attach_sirene(_sites(), _sirene("59271", 2.29, 51.02))
    assert near_other_commune["siret_at_site"].item() is True
    no_commune_no_point = _sites(
        insee_code=[None], irep_lon=[None], irep_lat=[None], icpe_lon=[None], icpe_lat=[None]
    )
    row = attach_sirene(no_commune_no_point, _sirene("59271", 2.29, 51.02)).row(0, named=True)
    assert row["siret_at_site"] is None and row["coord_source"] == "sirene"


def test_georisques_siret_replaces_a_head_office_siret():
    sites = _sites(icpe_siret=["22222222200022"])
    rows = [
        {"siret": "11111111100011", "naf": "70.10Z", "admin_status": "A", "insee_code": "75108",
         "lon": 2.31, "lat": 48.87, "company_name": "GROUP"},
        {"siret": "22222222200022", "naf": "24.10Z", "admin_status": "A", "insee_code": "59183",
         "lon": 2.25, "lat": 51.02, "company_name": "PLANT CO"},
    ]  # fmt: skip
    row = attach_sirene(sites, pl.DataFrame(rows, schema=sirene.SCHEMA)).row(0, named=True)
    assert (row["siret"], row["siren"], row["siret_source"]) == (
        "22222222200022", "222222222", "georisques")  # fmt: skip
    assert row["siret_at_site"] and row["naf"] == "24.10Z" and row["company"] == "PLANT CO"

    no_sirene = pl.DataFrame([], schema=sirene.SCHEMA)
    row = attach_sirene(sites, no_sirene).row(0, named=True)  # declared IREP SIRET kept
    assert (row["siret"], row["siret_source"], row["siret_at_site"]) == (
        "11111111100011", "irep", None)  # fmt: skip


def test_aiot_overrides_take_precedence_over_permits():
    installations = pl.DataFrame(
        {"installation_id": ["1", "2", "3"], "aiot": ["0000000001", None, None]}
    )
    overrides = pl.DataFrame({"installation_id": ["2"], "aiot": ["0000000009"], "reason": ["x"]})
    out = apply_aiot_overrides(installations, overrides)
    assert out["aiot"].to_list() == ["0000000001", "0000000009", None]
    assert out["aiot_method"].to_list() == ["permit_identifier", "manual_override", None]
