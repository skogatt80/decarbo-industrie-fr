"""Géorisques — API des installations classées (ICPE).

`GET /api/v1/installations_classees?codeAIOT=<code>` returns the installation with
its SIRET, coordinates and regulatory attributes (IED, Seveso, régime, état).
Used as the AIOT -> SIRET referential for ETS installations absent from IREP, and to
add regulatory attributes to every site. One cached JSON per AIOT code.
"""

from __future__ import annotations

import logging
from collections.abc import Iterable

import polars as pl

from ..http import Http, lookup_each
from ..keys import normalize_aiot, normalize_siret

log = logging.getLogger(__name__)

API_URL = "https://georisques.gouv.fr/api/v1/installations_classees"
# The API drops the connection without answering when a compressed response is requested,
# as httpx does by default (observed 2026-10). Answers are small: ask for plain JSON.
HEADERS = {"Accept-Encoding": "identity"}

SCHEMA = {
    "aiot": pl.String,
    "siret": pl.String,
    "name": pl.String,
    "address": pl.String,
    "postal_code": pl.String,
    "insee_code": pl.String,
    "commune": pl.String,
    "lon": pl.Float64,
    "lat": pl.Float64,
    "naf_division": pl.String,
    "regime": pl.String,
    "ied": pl.Boolean,
    "seveso_status": pl.String,
    "activity_status": pl.String,
    "is_industry": pl.Boolean,
    "national_priority": pl.Boolean,
    "inspection_service": pl.String,
    "updated": pl.String,
}


def _float(value: object) -> float | None:
    try:
        return float(value) if value is not None else None
    except (TypeError, ValueError):
        return None


def parse_record(record: dict) -> dict:
    address = ", ".join(
        str(record[k]).strip() for k in ("adresse1", "adresse2", "adresse3") if record.get(k)
    )
    return {
        "aiot": normalize_aiot(record.get("codeAIOT")),
        "siret": normalize_siret(record.get("siret")),
        "name": record.get("raisonSociale"),
        "address": address or None,
        "postal_code": record.get("codePostal"),
        "insee_code": record.get("codeInsee"),
        "commune": record.get("commune"),
        "lon": _float(record.get("longitude")),
        "lat": _float(record.get("latitude")),
        "naf_division": record.get("codeNaf"),
        "regime": record.get("regime"),
        "ied": record.get("ied"),
        "seveso_status": record.get("statutSeveso"),
        "activity_status": record.get("etatActivite"),
        "is_industry": record.get("industrie"),
        "national_priority": record.get("prioriteNationale"),
        "inspection_service": record.get("serviceAIOT"),
        "updated": record.get("date_maj"),
    }


def _lookup_one(http: Http, aiot: str) -> dict | None:
    cache = http.settings.raw_dir / "georisques" / "aiot" / f"{aiot}.json"
    params = {"codeAIOT": aiot, "page_size": 10}
    data = http.get_json(API_URL, params=params, cache_path=cache, headers=HEADERS)
    for record in data.get("data") or []:
        if normalize_aiot(record.get("codeAIOT")) == aiot:
            return parse_record(record)
    return None


def lookup(http: Http, aiots: Iterable[str]) -> tuple[pl.DataFrame, str]:
    """Look up AIOT codes (cached). Returns (installations found, detail)."""
    codes = sorted({a for a in aiots if a})
    found, unavailable = lookup_each(
        codes, lambda code: _lookup_one(http, code), http.settings.api_workers, "Géorisques"
    )
    detail = f"{len(found)}/{len(codes)} AIOT codes found"
    if unavailable:
        detail += f", {unavailable} unavailable"
    log.info("Géorisques: %s", detail)
    return pl.DataFrame(found, schema=SCHEMA), detail
