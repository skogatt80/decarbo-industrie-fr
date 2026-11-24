"""EU ETS — official 'verified emissions' workbook published by the Commission.

Source: Union Registry page (DG CLIMA), one workbook per year, published early April
(`verified_emissions_<N>_en.xlsx`), containing the whole history since 2008:
verified emissions and free allocation per installation and year, permit identifier,
main activity code and account closure.

Layout (verified on the 2025 file): sheet `data`, two notice rows, header on row 3;
non-numeric values are `n/a` (nothing reported/allocated) and `Excluded`.
The download link carries a document UUID that changes every year, so it is
resolved by scraping the page (with a known-good fallback).
"""

from __future__ import annotations

import html
import logging
import re
from datetime import date, datetime
from pathlib import Path

import openpyxl
import polars as pl

from ..http import Http, SourceUnavailable
from ..keys import aiot_from_permit

log = logging.getLogger(__name__)

PAGE_URL = (
    "https://climate.ec.europa.eu/eu-action/carbon-markets/"
    "eu-emissions-trading-system-eu-ets/union-registry_en"
)
BASE_URL = "https://climate.ec.europa.eu"
# Known-good link (verified 2026-10-28), used if the page layout changes.
FALLBACK = (
    2025,
    BASE_URL + "/document/download/53018483-62b3-499e-9ab9-b4a831cc44f4_en"
    "?filename=verified_emissions_2025_en.xlsx",
)
STATIONARY_ACCOUNT = "OPERATOR HOLDING ACCOUNT"

_LINK = re.compile(
    r"""href=["']([^"']*/document/download/[^"']*filename=verified_emissions_(\d{4})"""
    r"""[^"']*\.xlsx[^"']*)["']"""
)
_YEAR_COLUMN = re.compile(
    r"^(VERIFIED_EMISSIONS|ALLOCATION_RESERVE|ALLOCATION_TRANSITIONAL|ALLOCATION)_?(\d{4})$"
)
_FIELD = {
    "VERIFIED_EMISSIONS": "verified_t",
    "ALLOCATION": "allocation_t",
    "ALLOCATION_RESERVE": "allocation_reserve_t",
    "ALLOCATION_TRANSITIONAL": "allocation_transitional_t",
}
_MONTHS = {
    m: i
    for i, m in enumerate(
        ["JAN", "FEB", "MAR", "APR", "MAY", "JUN", "JUL", "AUG", "SEP", "OCT", "NOV", "DEC"], 1
    )
}

INSTALLATION_SCHEMA = {
    "registry_code": pl.String,
    "installation_id": pl.String,
    "installation_name": pl.String,
    "permit_id": pl.String,
    "aiot": pl.String,
    "activity_code": pl.Int32,
    "activity_label": pl.String,
    "account_type": pl.String,
    "is_open": pl.Boolean,
    "closure_date": pl.Date,
}
ANNUAL_SCHEMA = {
    "installation_id": pl.String,
    "year": pl.Int32,
    "verified_t": pl.Float64,
    "verified_status": pl.String,
    "allocation_t": pl.Float64,
    "allocation_reserve_t": pl.Float64,
    "allocation_transitional_t": pl.Float64,
}


def find_latest_workbook(page_html: str) -> tuple[int, str] | None:
    """(year, absolute URL) of the most recent verified-emissions workbook linked on the page."""
    hits = [(int(year), url) for url, year in _LINK.findall(page_html)]
    if not hits:
        return None
    year, url = max(hits)
    url = html.unescape(url)
    if url.startswith("/"):
        url = BASE_URL + url
    return year, url


def parse_value(value: object) -> tuple[float | None, str]:
    """Cell value -> (number, status) with status in reported/n/a/excluded/missing/unknown."""
    if value is None or value == "":
        return None, "missing"
    if isinstance(value, bool):
        return None, "unknown"
    if isinstance(value, int | float):
        return float(value), "reported"
    text = str(value).strip()
    lowered = text.lower()
    if lowered == "n/a":
        return None, "n/a"
    if lowered == "excluded":
        return None, "excluded"
    try:
        return float(text), "reported"
    except ValueError:
        return None, "unknown"


def parse_closure(value: object) -> date | None:
    """Account closure: 'OPEN' -> None, '09-SEP-20' -> date(2020, 9, 9)."""
    if value is None:
        return None
    if isinstance(value, datetime):
        return value.date()
    if isinstance(value, date):
        return value
    text = str(value).strip().upper()
    match = re.fullmatch(r"(\d{1,2})-([A-Z]{3})-(\d{2}|\d{4})", text)
    if not match or match[2] not in _MONTHS:
        return None
    year = int(match[3])
    if year < 100:
        year += 2000
    return date(year, _MONTHS[match[2]], int(match[1]))


def _as_id(value: object) -> str | None:
    if value is None:
        return None
    if isinstance(value, float) and value.is_integer():
        value = int(value)
    text = str(value).strip()
    return text or None


def _activity_labels(workbook: openpyxl.Workbook) -> dict[int, str]:
    if "activity codes" not in workbook.sheetnames:
        return {}
    labels: dict[int, str] = {}
    for row in workbook["activity codes"].iter_rows(min_row=2, values_only=True):
        if not row or row[0] is None:
            continue
        try:
            code = int(row[0])
        except (TypeError, ValueError):
            continue
        aligned = row[2] if len(row) > 2 and row[2] else row[1]
        labels[code] = str(aligned).strip() if aligned else ""
    return labels


def parse_workbook(path: Path, country: str | None = "FR") -> tuple[pl.DataFrame, pl.DataFrame]:
    """Parse the workbook into (installations, annual long table) for one registry code."""
    workbook = openpyxl.load_workbook(path, read_only=True, data_only=True)
    try:
        rows = workbook["data"].iter_rows(values_only=True)
        header: list[str] | None = None
        for _ in range(10):
            row = next(rows, None)
            if row and row[0] == "REGISTRY_CODE":
                header = ["" if c is None else str(c).strip() for c in row]
                break
        if header is None:
            raise ValueError(f"{path.name}: header row (REGISTRY_CODE) not found")
        ix = {name: i for i, name in enumerate(header)}
        required = [
            "REGISTRY_CODE", "INSTALLATION_NAME", "INSTALLATION_IDENTIFIER",
            "PERMIT_IDENTIFIER", "MAIN_ACTIVITY_TYPE_CODE", "ACCOUNT_CLOSURE",
        ]  # fmt: skip
        missing = [c for c in required if c not in ix]
        if missing:
            raise ValueError(f"{path.name}: missing columns {missing}")
        year_columns = [
            (i, _FIELD[m[1]], int(m[2])) for i, name in enumerate(header)
            if (m := _YEAR_COLUMN.match(name))
        ]  # fmt: skip

        installations: list[dict] = []
        annual: dict[tuple[str, int], dict] = {}
        for row in rows:
            if not row or row[ix["REGISTRY_CODE"]] is None:
                continue
            if country and row[ix["REGISTRY_CODE"]] != country:
                continue
            installation_id = _as_id(row[ix["INSTALLATION_IDENTIFIER"]])
            if installation_id is None:
                continue
            permit = _as_id(row[ix["PERMIT_IDENTIFIER"]])
            closure_raw = row[ix["ACCOUNT_CLOSURE"]]
            try:
                activity = int(row[ix["MAIN_ACTIVITY_TYPE_CODE"]])
            except (TypeError, ValueError):
                activity = None
            installations.append({
                "registry_code": row[ix["REGISTRY_CODE"]],
                "installation_id": installation_id,
                "installation_name": _as_id(row[ix["INSTALLATION_NAME"]]),
                "permit_id": permit,
                "aiot": aiot_from_permit(permit),
                "activity_code": activity,
                "activity_label": None,
                "account_type": _as_id(row[ix["ACCOUNT_TYPE"]]) if "ACCOUNT_TYPE" in ix else None,
                "is_open": str(closure_raw).strip().upper() == "OPEN",
                "closure_date": parse_closure(closure_raw),
            })  # fmt: skip
            for i, field, year in year_columns:
                value, status = parse_value(row[i])
                record = annual.setdefault(
                    (installation_id, year),
                    {"installation_id": installation_id, "year": year, "verified_t": None,
                     "verified_status": "missing", "allocation_t": None,
                     "allocation_reserve_t": None, "allocation_transitional_t": None},
                )  # fmt: skip
                record[field] = value
                if field == "verified_t":
                    record["verified_status"] = status
        labels = _activity_labels(workbook)
    finally:
        workbook.close()

    inst = pl.DataFrame(installations, schema=INSTALLATION_SCHEMA).with_columns(
        pl.col("activity_code")
        .map_elements(lambda c: labels.get(c), return_dtype=pl.String)
        .alias("activity_label")
    )
    allocation_cols = ["allocation_t", "allocation_reserve_t", "allocation_transitional_t"]
    yearly = pl.DataFrame(list(annual.values()), schema=ANNUAL_SCHEMA).filter(
        pl.col("verified_t").is_not_null()
        | (pl.col("verified_status") == "excluded")
        | pl.any_horizontal(pl.col(allocation_cols).is_not_null())
    )
    return inst, yearly


def load(http: Http) -> tuple[pl.DataFrame, pl.DataFrame, str]:
    """Download the latest workbook and parse it. Returns (installations, annual, detail)."""
    raw = http.settings.raw_dir / "eu_registry"
    try:
        page = http.get_text(PAGE_URL, raw / "union_registry_page.html", max_age_days=7)
        found = find_latest_workbook(page)
        if found is None:
            log.warning("no verified-emissions link found on the registry page: using fallback")
    except SourceUnavailable as exc:
        log.warning("registry page unavailable (%s)", exc)
        found = None
    if found is None:
        cached = sorted(raw.glob("verified_emissions_*.xlsx"))
        found = (int(cached[-1].stem.split("_")[2]), "") if cached else FALLBACK
    year, url = found
    dest = raw / f"verified_emissions_{year}.xlsx"
    path = http.fetch(url, dest) if url else dest
    installations, annual = parse_workbook(path, http.settings.country)
    detail = f"workbook {year}, {installations.height} installations ({http.settings.country})"
    log.info("EU ETS: %s", detail)
    return installations, annual, detail
