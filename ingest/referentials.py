"""Versioned reference tables (`referentiels/*.csv`), hand-maintained and sourced row by row.

They are part of the code: a malformed file is a bug, so loading fails loudly
(`ReferentialError`) instead of degrading like a remote source.
"""

from __future__ import annotations

from dataclasses import dataclass
from pathlib import Path

import polars as pl

from .keys import normalize_aiot

COLUMNS = {
    "top50": ["site_id", "company", "site_label", "commune", "department", "source", "note"],
    "aiot_overrides": ["installation_id", "aiot", "reason"],
    "filiere_rules": ["scheme", "code", "filiere", "note"],
    "filiere_overrides": ["site_id", "filiere", "reason"],
    "nace_inventory_sector": ["code", "sector", "note"],
    "nace_fuite_carbone": ["code", "level", "description", "criterion"],
    "aid_families": ["pattern", "family", "note"],
    "levers": ["pattern", "lever", "note"],
    "innovation_fund_fr": [
        "acronym", "title", "topic", "sector", "start_date", "participants",
        "expected_avoidance_t", "grant_meur", "in_country_totals", "site_id", "note", "source",
    ],
    "top50_objectives": [
        "source", "scope", "emissions_perimeter", "base_year", "target_2030_central_pct",
        "target_2030_ambitious_pct", "target_2050_central_pct", "target_2050_ambitious_pct",
        "levers", "note",
    ],
}  # fmt: skip
# Typed columns (the others stay text).
TYPES = {
    "innovation_fund_fr": {"start_date": pl.Date, "expected_avoidance_t": pl.Float64,
                           "grant_meur": pl.Float64, "in_country_totals": pl.Boolean},
    "top50_objectives": {"base_year": pl.Int32, "target_2030_central_pct": pl.Float64,
                         "target_2030_ambitious_pct": pl.Float64,
                         "target_2050_central_pct": pl.Float64,
                         "target_2050_ambitious_pct": pl.Float64},
}  # fmt: skip
# Code format per scheme: NACE digits (prefixes), ETS activity number, E-PRTR annex I
# activity as "8.b.ii." (dot-terminated so that "3.c.i." is not a prefix of "3.c.iii.").
RULE_CODE_PATTERNS = {"ets_activity": r"^\d+$", "nace": r"^\d+$", "eprtr": r"^\d+\.([a-z]+\.)*$"}
LEAKAGE_LEVELS = {"nace4", "prodcom"}


class ReferentialError(ValueError):
    """A reference table is missing, malformed or inconsistent."""


@dataclass(frozen=True)
class Referentials:
    top50: pl.DataFrame
    aiot_overrides: pl.DataFrame
    filiere_rules: pl.DataFrame
    filiere_overrides: pl.DataFrame
    nace_inventory_sector: pl.DataFrame
    nace_fuite_carbone: pl.DataFrame
    aid_families: pl.DataFrame
    levers: pl.DataFrame
    innovation_fund: pl.DataFrame
    top50_objectives: pl.DataFrame


def _read(directory: Path, name: str) -> pl.DataFrame:
    path = directory / f"{name}.csv"
    if not path.exists():
        raise ReferentialError(f"missing reference table {path}")
    frame = pl.read_csv(path, infer_schema=False)
    missing = [c for c in COLUMNS[name] if c not in frame.columns]
    if missing:
        raise ReferentialError(f"{path.name}: missing columns {missing}")
    frame = frame.select(COLUMNS[name])
    try:
        return frame.with_columns(
            pl.col(c).str.to_lowercase().replace_strict({"true": True, "false": False})
            if t == pl.Boolean
            else pl.col(c).str.to_date("%Y-%m-%d")
            if t == pl.Date
            else pl.col(c).cast(t)
            for c, t in TYPES.get(name, {}).items()
        )
    except pl.exceptions.PolarsError as exc:
        raise ReferentialError(f"{path.name}: bad value type: {exc}") from exc


def _check(condition: bool, message: str) -> None:
    if not condition:
        raise ReferentialError(message)


def _check_patterns(frame: pl.DataFrame, name: str) -> None:
    """Every pattern must compile with the polars (Rust) regex engine."""
    for pattern in frame["pattern"]:
        try:
            pl.Series([""]).str.contains(pattern)
        except pl.exceptions.ComputeError as exc:
            raise ReferentialError(f"{name}.csv: invalid pattern {pattern!r}: {exc}") from exc


def load(directory: Path) -> Referentials:
    top50 = _read(directory, "top50")
    _check(top50["site_id"].is_duplicated().sum() == 0, "top50.csv: duplicated site_id")
    _check(
        all(normalize_aiot(v) == v for v in top50["site_id"]), "top50.csv: site_id must be an AIOT"
    )

    overrides = _read(directory, "aiot_overrides")
    _check(
        overrides["installation_id"].is_duplicated().sum() == 0,
        "aiot_overrides.csv: duplicated installation_id",
    )
    _check(
        all(normalize_aiot(v) == v for v in overrides["aiot"]),
        "aiot_overrides.csv: aiot must have 10 digits",
    )

    rules = _read(directory, "filiere_rules")
    schemes = set(RULE_CODE_PATTERNS)
    _check(set(rules["scheme"]) <= schemes, f"filiere_rules.csv: scheme not in {schemes}")
    _check(
        rules.select("scheme", "code").is_duplicated().sum() == 0,
        "filiere_rules.csv: duplicated (scheme, code)",
    )
    for scheme, pattern in RULE_CODE_PATTERNS.items():
        codes = rules.filter(pl.col("scheme") == scheme)["code"]
        _check(codes.str.contains(pattern).all(), f"filiere_rules.csv: bad {scheme} code")

    overrides_f = _read(directory, "filiere_overrides")
    _check(
        overrides_f["site_id"].is_duplicated().sum() == 0,
        "filiere_overrides.csv: duplicated site_id",
    )
    unknown = set(overrides_f["filiere"]) - set(rules["filiere"])
    _check(not unknown, f"filiere_overrides.csv: filières not used by any rule: {unknown}")

    sectors = _read(directory, "nace_inventory_sector")
    _check(sectors["code"].is_duplicated().sum() == 0, "nace_inventory_sector.csv: duplicated code")
    _check(
        sectors["code"].str.contains(r"^\d+$").all(),
        "nace_inventory_sector.csv: codes must be digits",
    )

    leakage = _read(directory, "nace_fuite_carbone")
    _check(
        set(leakage["level"]) <= LEAKAGE_LEVELS,
        f"nace_fuite_carbone.csv: level not in {LEAKAGE_LEVELS}",
    )
    families = _read(directory, "aid_families")
    _check_patterns(families, "aid_families")
    levers = _read(directory, "levers")
    _check_patterns(levers, "levers")
    fund = _read(directory, "innovation_fund_fr")
    _check(fund["acronym"].is_duplicated().sum() == 0, "innovation_fund_fr.csv: duplicated acronym")
    linked = fund["site_id"].drop_nulls()
    _check(
        all(normalize_aiot(v) == v for v in linked),
        "innovation_fund_fr.csv: site_id must be an AIOT",
    )
    objectives = _read(directory, "top50_objectives")
    _check(
        set(objectives["source"]) == set(top50["source"]),
        "top50_objectives.csv: one row per contract of top50.csv (same source links)",
    )
    return Referentials(
        top50, overrides, rules, overrides_f, sectors, leakage, families, levers, fund, objectives
    )
