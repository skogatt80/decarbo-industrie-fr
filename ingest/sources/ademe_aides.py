"""ADEME — aides financières attribuées (data.gouv.fr, since 2021).

CSV (',' separated, UTF-8), one line per aid: `idBeneficiaire` is the beneficiary
SIRET, `referenceDecision` the ADEME agreement number, `objet` a free-text project
description, `dispositifAide` the funding scheme (e.g. "Décarbonation de l'industrie").
"""

from __future__ import annotations

import logging
from pathlib import Path

import polars as pl

from ..http import Http

log = logging.getLogger(__name__)

# Stable data.gouv redirect to the current CSV resource (verified 2026-10-28).
RESOURCE_URL = "https://www.data.gouv.fr/api/1/datasets/r/a514049e-6213-4b7e-81e2-5443fb7cd375"

RENAME = {
    "Nom de l attribuant": "granting_body",
    "dateConvention": "agreement_date",
    "referenceDecision": "agreement_ref",
    "nomBeneficiaire": "beneficiary",
    "idBeneficiaire": "beneficiary_id",
    "objet": "purpose",
    "dispositifAide": "scheme",
    "montant": "amount_eur",
    "nature": "nature",
    "conditionsVersement": "payment_terms",
    "datesPeriodeVersement": "payment_dates",
    "notificationUE": "eu_notified",
}
REQUIRED = ["dateConvention", "referenceDecision", "idBeneficiaire", "objet", "montant"]
SCHEMA = {
    **{name: pl.String for name in RENAME.values()},
    "agreement_date": pl.Date,
    "amount_eur": pl.Float64,
    "siret": pl.String,
    "siren": pl.String,
}


def parse(path: Path) -> pl.DataFrame:
    frame = pl.read_csv(path, infer_schema=False, encoding="utf8-lossy")
    missing = [c for c in REQUIRED if c not in frame.columns]
    if missing:
        raise ValueError(f"{path.name}: missing columns {missing}")
    frame = frame.rename({k: v for k, v in RENAME.items() if k in frame.columns})
    frame = frame.with_columns(
        pl.lit(None, dtype=pl.String).alias(c) for c in RENAME.values() if c not in frame.columns
    )
    digits = pl.col("beneficiary_id").str.replace_all(r"\D", "")
    return (
        frame.with_columns(
            pl.col("agreement_date").str.strip_chars().str.to_date("%Y-%m-%d", strict=False),
            pl.col("amount_eur")
            .str.strip_chars()
            .str.replace(",", ".")
            .cast(pl.Float64, strict=False),
            pl.when(digits.str.len_chars() == 14).then(digits).alias("siret"),
        )
        .with_columns(pl.col("siret").str.slice(0, 9).alias("siren"))
        .select(list(SCHEMA))
    )


def load(http: Http) -> tuple[pl.DataFrame, str]:
    path = http.fetch(RESOURCE_URL, http.settings.raw_dir / "ademe" / "aides_financieres.csv")
    frame = parse(path)
    dates = frame["agreement_date"].drop_nulls()
    detail = f"{frame.height} aids" + (f", {dates.min()} to {dates.max()}" if len(dates) else "")
    log.info("ADEME: %s", detail)
    return frame, detail
