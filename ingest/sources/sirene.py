"""SIRENE (INSEE) attributes of the site establishments, via the API recherche-entreprises.

`GET /search?q=<siret>` returns the company with the establishment matching the SIRET
in `matching_etablissements`: employee band, NAF rév. 2 and NAF 2025, administrative
status, WGS84 coordinates. One call per SIRET (~1 s, 7 calls/s max), cached per SIRET.

The monthly bulk file (StockEtablissement, 2.2 GB) was dropped: a remote filtered read
touches 292 of its 358 row groups for the site SIRETs and times out, and a full download
is too slow on a modest connection (measured 2026-10, see docs/sources.md).
"""

from __future__ import annotations

import logging
from collections.abc import Iterable

import polars as pl

from ..http import Http, lookup_each

log = logging.getLogger(__name__)

API_URL = "https://recherche-entreprises.api.gouv.fr/search"

SCHEMA = {
    "siret": pl.String,
    "employee_band": pl.String,
    "employee_band_year": pl.Int64,
    "admin_status": pl.String,
    "naf": pl.String,
    "naf25": pl.String,
    "usual_name": pl.String,
    "company_name": pl.String,
    "insee_code": pl.String,
    "diffusion_status": pl.String,
    "lon": pl.Float64,
    "lat": pl.Float64,
}


def _number(value: object, kind: type[int] | type[float]) -> int | float | None:
    try:
        return kind(value) if value not in (None, "") else None
    except (TypeError, ValueError):
        return None


def keep_establishment(answer: dict, siret: str) -> dict:
    """The establishment matching `siret` and its company name, nothing else.

    Drops the rest of the answer before caching, notably `dirigeants` (personal data).
    """
    for company in answer.get("results") or []:
        for etab in company.get("matching_etablissements") or []:
            if etab.get("siret") == siret:
                return {"etablissement": etab, "nom_complet": company.get("nom_complet")}
    return {}


def parse_establishment(siret: str, kept: dict) -> dict | None:
    etab = kept.get("etablissement")
    if not etab:
        return None
    return {
        "siret": siret,
        "employee_band": etab.get("tranche_effectif_salarie"),
        "employee_band_year": _number(etab.get("annee_tranche_effectif_salarie"), int),
        "admin_status": etab.get("etat_administratif"),
        "naf": etab.get("activite_principale"),
        "naf25": etab.get("activite_principale_naf25"),
        "usual_name": etab.get("nom_commercial"),
        "company_name": kept.get("nom_complet"),
        "insee_code": etab.get("commune"),
        "diffusion_status": etab.get("statut_diffusion_etablissement"),
        "lon": _number(etab.get("longitude"), float),
        "lat": _number(etab.get("latitude"), float),
    }


def _lookup_one(http: Http, siret: str) -> dict | None:
    cache = http.settings.raw_dir / "sirene" / "siret" / f"{siret}.json"
    kept = http.get_json(
        API_URL,
        params={"q": siret, "page": 1, "per_page": 1},
        cache_path=cache,
        keep=lambda answer: keep_establishment(answer, siret),
    )
    return parse_establishment(siret, kept)


def fetch(http: Http, sirets: Iterable[str | None]) -> tuple[pl.DataFrame, str]:
    """SIRENE attributes for a set of SIRETs (cached). Returns (establishments found, detail)."""
    wanted = sorted({s for s in sirets if s})
    if not wanted:
        return pl.DataFrame([], schema=SCHEMA), "no SIRET requested"
    found, unavailable = lookup_each(
        wanted, lambda siret: _lookup_one(http, siret), http.settings.api_workers, "SIRENE"
    )
    detail = f"{len(found)}/{len(wanted)} SIRET found"
    if unavailable:
        detail += f", {unavailable} unavailable"
    log.info("SIRENE: %s", detail)
    return pl.DataFrame(found, schema=SCHEMA), detail
