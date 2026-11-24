"""IREP — Registre français des émissions polluantes (Géorisques).

One archive per year: https://files.georisques.fr/irep/<year>.zip containing
`<year>/etablissements.csv` and `<year>/emissions.csv` (';' separated, UTF-8;
schema verified stable over 2008-2025).

- `identifiant` is the AIOT code (site key); `numero_siret` is always filled.
- Coordinates come with their EPSG code (4326, but also 27572/2154/UTM in older years).
- CO2 is published above 10 kt/yr only; below that `quantite` reads '< seuil'
  (kept as a below-threshold flag, never as zero). Quantities are in kg/yr.
"""

from __future__ import annotations

import csv
import io
import logging
import zipfile
from pathlib import Path

import polars as pl

from ..geo import DEPARTMENT_TO_REGION, normalize_department, to_wgs84_many
from ..http import Http, SourceUnavailable
from ..keys import normalize_aiot, normalize_siret

log = logging.getLogger(__name__)

URL = "https://files.georisques.fr/irep/{year}.zip"
CO2_PREFIX = "dioxyde de carbone (co2)"

ESTABLISHMENT_SCHEMA = {
    "year": pl.Int32,
    "aiot": pl.String,
    "name": pl.String,
    "siret": pl.String,
    "address": pl.String,
    "postal_code": pl.String,
    "insee_code": pl.String,
    "commune": pl.String,
    "department": pl.String,
    "region_code": pl.String,
    "lon": pl.Float64,
    "lat": pl.Float64,
    "ape": pl.String,
    "ape_label": pl.String,
    "eprtr_activity": pl.String,
}
CO2_SCHEMA = {
    "aiot": pl.String,
    "year": pl.Int32,
    "kind": pl.String,
    "value_t": pl.Float64,
    "below_threshold": pl.Boolean,
}
_ESTABLISHMENT_COLUMNS = [
    "identifiant", "nom_etablissement", "numero_siret", "adresse", "code_postal", "code_insee",
    "commune", "code_departement", "coordonnees_x", "coordonnees_y", "code_epsg", "code_ape",
]  # fmt: skip
_EMISSION_COLUMNS = ["identifiant", "annee_emission", "milieu", "polluant", "quantite", "unite"]


def _decode(raw: bytes) -> str:
    try:
        return raw.decode("utf-8-sig")
    except UnicodeDecodeError:
        return raw.decode("cp1252")


def _read_csv(archive: zipfile.ZipFile, member: str, required: list[str]) -> list[dict[str, str]]:
    reader = csv.DictReader(io.StringIO(_decode(archive.read(member))), delimiter=";")
    missing = [c for c in required if c not in (reader.fieldnames or [])]
    if missing:
        raise ValueError(f"{member}: missing columns {missing}")
    rows = []
    for row in reader:
        if None in row:  # more fields than the header: malformed line
            log.debug("%s: skipping malformed line %s", member, reader.line_num)
            continue
        rows.append({k: (v or "").strip() for k, v in row.items()})
    return rows


def _number(text: str) -> float | None:
    text = text.replace(" ", "").replace(" ", "").replace(",", ".")
    if not text:
        return None
    try:
        return float(text)
    except ValueError:
        return None


def co2_kind(pollutant: str) -> str | None:
    """'total', 'fossil' (non-biomass) or 'biomass' for the three IREP CO2 lines."""
    label = pollutant.strip().lower()
    if not label.startswith(CO2_PREFIX):
        return None
    if "total" in label:
        return "total"
    if "non biomasse" in label:
        return "fossil"
    if "biomasse" in label:
        return "biomass"
    return None


def parse_establishments(rows: list[dict[str, str]], year: int) -> pl.DataFrame:
    records = []
    xs, ys, epsgs = [], [], []
    for row in rows:
        aiot = normalize_aiot(row["identifiant"])
        if aiot is None:
            continue
        department = normalize_department(row["code_departement"])
        try:
            epsg = int(row["code_epsg"]) if row["code_epsg"] else None
        except ValueError:
            epsg = None
        xs.append(_number(row["coordonnees_x"]))
        ys.append(_number(row["coordonnees_y"]))
        epsgs.append(epsg)
        records.append({
            "year": year,
            "aiot": aiot,
            "name": row["nom_etablissement"] or None,
            "siret": normalize_siret(row["numero_siret"]),
            "address": row["adresse"] or None,
            "postal_code": row["code_postal"] or None,
            "insee_code": row["code_insee"] or None,
            "commune": row["commune"] or None,
            "department": department,
            "region_code": DEPARTMENT_TO_REGION.get(department) if department else None,
            "lon": None,
            "lat": None,
            "ape": row["code_ape"] or None,
            "ape_label": row.get("libelle_ape") or None,
            "eprtr_activity": row.get("code_eprtr") or None,
        })  # fmt: skip
    lons, lats = to_wgs84_many(xs, ys, epsgs)
    for record, lon, lat in zip(records, lons, lats, strict=True):
        record["lon"], record["lat"] = lon, lat
    return pl.DataFrame(records, schema=ESTABLISHMENT_SCHEMA)


def parse_co2(rows: list[dict[str, str]]) -> pl.DataFrame:
    records = []
    for row in rows:
        if row["milieu"].lower() != "air":
            continue
        kind = co2_kind(row["polluant"])
        aiot = normalize_aiot(row["identifiant"])
        if kind is None or aiot is None:
            continue
        quantity = row["quantite"]
        below = "seuil" in quantity.lower()
        value = None if below else _number(quantity)
        unit = row["unite"].lower()
        if value is not None:
            if unit.startswith("kg"):
                value /= 1000
            elif not unit.startswith("t"):
                log.warning("IREP: unknown unit %r for %s, value dropped", row["unite"], aiot)
                value = None
        try:
            year = int(row["annee_emission"])
        except ValueError:
            continue
        records.append(
            {"aiot": aiot, "year": year, "kind": kind, "value_t": value, "below_threshold": below}
        )
    frame = pl.DataFrame(records, schema=CO2_SCHEMA)
    # Duplicate lines (same site/year/kind) are summed; a numeric value wins over '< seuil'.
    # (`sum` of only nulls is 0 in polars, hence the explicit null when no value exists.)
    return (
        frame.group_by(["aiot", "year", "kind"], maintain_order=True)
        .agg(
            pl.col("value_t").sum(),
            pl.col("value_t").is_not_null().any().alias("has_value"),
            pl.col("below_threshold").any(),
        )
        .with_columns(
            pl.when(pl.col("has_value")).then(pl.col("value_t")).alias("value_t"),
            (pl.col("below_threshold") & ~pl.col("has_value")).alias("below_threshold"),
        )
        .select(list(CO2_SCHEMA))
    )


def parse_archive(path: Path, year: int) -> tuple[pl.DataFrame, pl.DataFrame]:
    with zipfile.ZipFile(path) as archive:
        establishments = _read_csv(archive, f"{year}/etablissements.csv", _ESTABLISHMENT_COLUMNS)
        emissions = _read_csv(archive, f"{year}/emissions.csv", _EMISSION_COLUMNS)
    return parse_establishments(establishments, year), parse_co2(emissions)


def load(http: Http, years: tuple[int, ...]) -> tuple[pl.DataFrame, pl.DataFrame, str]:
    """Download and parse several years. Missing years are logged and skipped."""
    establishments, co2, failed = [], [], []
    for year in years:
        dest = http.settings.raw_dir / "irep" / f"{year}.zip"
        try:
            path = http.fetch(URL.format(year=year), dest)
            etab, emissions = parse_archive(path, year)
        except (SourceUnavailable, KeyError, ValueError, zipfile.BadZipFile) as exc:
            log.warning("IREP %s unavailable: %s", year, exc)
            failed.append(year)
            continue
        establishments.append(etab)
        co2.append(emissions)
        log.info("IREP %s: %s establishments, %s CO2 lines", year, etab.height, emissions.height)
    if not establishments:
        raise SourceUnavailable(f"no IREP year could be loaded ({years[0]}-{years[-1]})")
    loaded = sorted(set(years) - set(failed))
    detail = f"years {loaded[0]}-{loaded[-1]}" + (f", missing {failed}" if failed else "")
    return pl.concat(establishments), pl.concat(co2), detail
