import polars as pl

from ingest.build import aids as A
from ingest.build import projects
from ingest.sources import ademe_aides, sirene

from .test_perimeter import REFS


def _aids(rows: list[dict]) -> pl.DataFrame:
    return pl.DataFrame(rows, schema=ademe_aides.SCHEMA)


def test_fold():
    assert A.fold("Saint-Pierre-la-Cour") == " saint pierre la cour "
    assert A.fold("St Égrève (38)") == " saint egreve 38 "
    assert A.fold(None) is None


def test_classify_aids():
    aids = _aids([
        {"agreement_ref": "1", "scheme": "AAP DECARB IND (PDR-FDI)", "amount_eur": 10.0,
         "purpose": "Installation d'un four XXL électrique et récupération de chaleur fatale"},
        {"agreement_ref": "2", "scheme": None, "amount_eur": 5.0,
         "purpose": "Etude de faisabilité d'une chaufferie biomasse"},
        {"agreement_ref": "3", "scheme": "Fonds vert", "amount_eur": 1.0, "purpose": "Divers"},
    ])  # fmt: skip
    out = {r["agreement_ref"]: r for r in A.classify_aids(aids, REFS).iter_rows(named=True)}
    first = out["1"]
    assert first["aid_family"] == "Décarbonation de l'industrie"  # from the scheme
    assert first["lever"] == "Électrification"
    assert first["levers"] == "Électrification; Chaleur fatale" and not first["is_study"]
    assert out["2"]["aid_family"] == "Chaleur biomasse" and out["2"]["is_study"]  # from purpose
    assert out["3"]["aid_family"] == "Autre" and out["3"]["levers"] is None
    ids = [r["aid_id"] for r in out.values()]
    assert len(set(ids)) == 3 and ids == [r["aid_id"] for r in out.values()]
    again = A.classify_aids(aids, REFS)["aid_id"].to_list()
    assert sorted(again) == sorted(ids)  # stable across runs


def _sites() -> pl.DataFrame:
    return pl.DataFrame({
        "site_id": ["lestrem", "vic", "power", "solo"],
        "siren": ["111111111", "111111111", "222222222", "333333333"],
        "commune": ["LESTREM", "MONTIGNY-LENGRAIN", "PARIS", "AIRVAULT"],
        "insee_code": ["62502", "02520", "75056", "79005"],
        "lon": [2.62, 3.10, 2.35, -0.14], "lat": [50.62, 49.37, 48.85, 46.82],
        "is_industrial": [True, True, False, True],
    })  # fmt: skip


def _identifiers() -> pl.DataFrame:
    return pl.DataFrame({
        "site_id": ["lestrem", "vic", "power", "solo"],
        "scheme": ["siret"] * 4,
        "value": ["11111111100010", "11111111100028", "22222222200019", "33333333300011"],
        "source": ["irep"] * 4, "method": ["x"] * 4,
    })  # fmt: skip


def _place(rows: list[tuple[str, str, float, float]]) -> pl.DataFrame:
    return pl.DataFrame(
        [{"siret": s, "insee_code": i, "lon": x, "lat": y} for s, i, x, y in rows],
        schema=sirene.SCHEMA,
    )


def test_link_aids_rules():
    aids = A.classify_aids(_aids([
        # head office SIRET (located at Lestrem) but the purpose cites the other site
        {"agreement_ref": "a", "siret": "11111111100010", "siren": "111111111",
         "purpose": "Chaufferie biomasse sur le site de Montigny Lengrain", "amount_eur": 1.0},
        # SIRET of the Lestrem site, establishment at the site
        {"agreement_ref": "b", "siret": "11111111100010", "siren": "111111111",
         "purpose": "Electrification", "amount_eur": 2.0},
        # another establishment of the company, located near Vic
        {"agreement_ref": "c", "siret": "11111111100036", "siren": "111111111",
         "purpose": "Etude", "amount_eur": 3.0},
        # another establishment, elsewhere: stays at company level
        {"agreement_ref": "d", "siret": "11111111100044", "siren": "111111111",
         "purpose": "Etude", "amount_eur": 4.0},
        # single-site company, aid establishment not located
        {"agreement_ref": "e", "siret": "33333333300029", "siren": "333333333",
         "purpose": "Capture du CO2", "amount_eur": 5.0},
        # company owning only a non-industrial site: out of scope
        {"agreement_ref": "f", "siret": "22222222200019", "siren": "222222222",
         "purpose": "Réseau de chaleur", "amount_eur": 6.0},
    ]), REFS)  # fmt: skip
    place = _place([
        ("11111111100010", "62502", 2.62, 50.62), ("11111111100036", "02520", 3.11, 49.37),
        ("11111111100044", "69123", 4.83, 45.76),
    ])  # fmt: skip
    links = A.link_aids(aids, _sites(), _identifiers(), place)
    by_ref = dict(
        links.join(aids.select("aid_id", "agreement_ref"), on="aid_id")
        .select("agreement_ref", pl.struct("site_id", "method"))
        .iter_rows()
    )
    assert by_ref["a"] == {"site_id": "vic", "method": "siren_commune"}
    assert by_ref["b"] == {"site_id": "lestrem", "method": "siret"}
    assert by_ref["c"] == {"site_id": "vic", "method": "siren_location"}
    assert by_ref["d"] == {"site_id": None, "method": "company"}
    assert by_ref["e"] == {"site_id": "solo", "method": "siren_single_site"}
    assert "f" not in by_ref

    totals = A.site_totals(links, aids).sort("site_id")
    assert totals["site_id"].to_list() == ["lestrem", "solo", "vic"]
    assert totals.filter(pl.col("site_id") == "vic")["aid_eur"].item() == 4.0
    assert totals.filter(pl.col("site_id") == "solo")["aid_decarb_eur"].item() == 0.0


def test_head_office_siret_of_the_site_is_not_enough():
    aids = A.classify_aids(_aids([
        {"agreement_ref": "g", "siret": "11111111100010", "siren": "111111111",
         "purpose": "Réseau de chaleur de Lille", "amount_eur": 1.0},
    ]), REFS)  # fmt: skip
    elsewhere = _place([("11111111100010", "92026", 2.24, 48.89)])  # SIRENE: La Défense
    link = A.link_aids(aids, _sites(), _identifiers(), elsewhere).row(0, named=True)
    assert link["site_id"] is None and link["method"] == "company"


def test_referentials_for_projects():
    assert REFS.innovation_fund.height == 39
    in_totals = REFS.innovation_fund.filter(pl.col("in_country_totals"))
    assert round(in_totals["grant_meur"].sum(), 1) == 2087.7  # fiche: EUR 2.1 billion
    assert in_totals["expected_avoidance_t"].sum() == 138_181_269  # fiche total
    assert REFS.top50_objectives.height == 32


def test_project_columns_per_site():
    cols = {r["site_id"]: r for r in projects.site_columns(REFS).iter_rows(named=True)}
    dunkirk, vicat = cols["0007000956"], cols["0006102824"]
    assert dunkirk["target_2030_central_pct"] == -35 and dunkirk["if_projects"] is None
    assert "Dunkerque, Fos-sur-Mer et Florange" in dunkirk["objective_scope"]
    assert vicat["if_projects"] == "VAIA" and vicat["if_grant_meur"] == 150.0
    assert cols["0005800350"]["contract"] is None  # IF project of a site outside the TOP 50
