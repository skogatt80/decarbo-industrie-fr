"""ADEME aids: classification (family, levers) and link to sites.

Classification (referentiels/aid_families.csv, levers.csv): regular expressions on the
scheme and purpose texts, lower-cased and without accents. The family comes from the
scheme when it matches, otherwise from the purpose; every lever found is kept, the first
in file order being the main one.

Link to industrial sites (`is_industrial`), first rule that gives exactly one site
(`method`):
  1. `siren_commune`: a site of the same company whose commune the purpose cites;
  2. `siret`: the aid SIRET is a known SIRET of the site, unless SIRENE places the aid
     establishment elsewhere (head office SIRET also declared for the site); several
     sites with this SIRET stay unlinked;
  3. `siren_location`: a site of the same company where the aid establishment is (same
     commune or within SIRET_NEAR_KM, SIRENE);
  4. `siren_single_site`: the company's only site, unless SIRENE places the aid
     establishment elsewhere;
  5. otherwise `company` (no site): the aid is never split between sites.
Public bodies and energy or waste operators are left out: their head office often sits on
a plant while their aids fund projects elsewhere.
"""

from __future__ import annotations

import hashlib
import re
import unicodedata

import polars as pl

from ..geo import haversine_km
from ..referentials import Referentials
from .sites import SIRET_NEAR_KM

OTHER = "Autre"
STUDY_PATTERN = r"\betudes?\b|faisabilite|\baudit|diagnostic"
# Families counted as decarbonisation of the site in the per-site totals.
DECARBONISATION_FAMILIES = [
    "Décarbonation de l'industrie", "Chaleur fatale", "Chaleur biomasse",
    "Autres chaleurs renouvelables", "CSR, biogaz et méthanisation", "Hydrogène",
]  # fmt: skip
# Commune names shorter than this are not searched in purposes (false positives: "Eu").
MIN_COMMUNE_CHARS = 4
LINK_SCHEMA = {"aid_id": pl.String, "siren": pl.String, "site_id": pl.String, "method": pl.String}


def fold(text: str | None) -> str | None:
    """' Saint pierre la cour ' style: lower case, no accents, words separated by spaces."""
    if text is None:
        return None
    decomposed = unicodedata.normalize("NFKD", text)
    plain = "".join(c for c in decomposed if not unicodedata.combining(c)).lower()
    words = re.sub(r"[^a-z0-9]+", " ", plain)
    words = re.sub(r"\bste\b", "sainte", re.sub(r"\bst\b", "saint", words))
    return f" {words.strip()} "


def _folded(column: str) -> pl.Expr:
    return pl.col(column).map_elements(fold, return_dtype=pl.String)


def _aid_id(row: tuple) -> str:
    digest = hashlib.sha1("|".join("" if v is None else str(v) for v in row).encode())
    return f"{row[0]}-{digest.hexdigest()[:8]}"


def _first_match(text: pl.Expr, rules: pl.DataFrame, label: str) -> pl.Expr:
    out = pl.lit(None, dtype=pl.String)
    for pattern, value in reversed(rules.select("pattern", label).rows()):
        out = pl.when(text.str.contains(pattern)).then(pl.lit(value)).otherwise(out)
    return out


def classify_aids(aids: pl.DataFrame, refs: Referentials) -> pl.DataFrame:
    """Add `aid_id`, `aid_family`, `lever`, `levers` and `is_study` to the ADEME aids."""
    ids = [_aid_id(row) for row in aids.select("agreement_ref", pl.exclude("agreement_ref")).rows()]
    folded = aids.with_columns(
        _folded("scheme").alias("_scheme"), _folded("purpose").alias("_purpose")
    ).with_columns(
        pl.concat_str([pl.col("_scheme").fill_null(""), pl.col("_purpose").fill_null("")]).alias(
            "_text"
        )
    )
    families, levers = refs.aid_families, refs.levers
    matched = [
        pl.when(pl.col("_text").str.contains(pattern)).then(pl.lit(lever))
        for pattern, lever in levers.select("pattern", "lever").rows()
    ]
    return folded.with_columns(
        pl.Series("aid_id", ids, dtype=pl.String),
        pl.coalesce(
            _first_match(pl.col("_scheme"), families, "family"),
            _first_match(pl.col("_purpose"), families, "family"),
            pl.lit(OTHER),
        ).alias("aid_family"),
        _first_match(pl.col("_text"), levers, "lever").alias("lever"),
        pl.concat_list(matched).list.drop_nulls().list.join("; ").replace("", None).alias("levers")
        if matched
        else pl.lit(None, dtype=pl.String).alias("levers"),
        pl.col("_text").str.contains(STUDY_PATTERN).alias("is_study"),
    ).drop("_scheme", "_purpose", "_text")


def sirets_to_locate(aids: pl.DataFrame, known: list[str]) -> list[str]:
    """SIRETs of aids received by a company owning a site, not yet in `known`."""
    companies = {siret[:9] for siret in known}
    wanted = aids.filter(pl.col("siren").is_in(list(companies)) & ~pl.col("siret").is_in(known))
    return sorted(wanted["siret"].drop_nulls().unique().to_list())


def _one_site(candidates: pl.DataFrame, method: str) -> pl.DataFrame:
    """Aids with exactly one candidate site, as link rows."""
    single = (
        candidates.group_by("aid_id")
        .agg(pl.col("site_id").unique())
        .filter(pl.col("site_id").list.len() == 1)
    )
    return single.select("aid_id", pl.col("site_id").list.first(), pl.lit(method).alias("method"))


def link_aids(
    aids: pl.DataFrame,
    sites: pl.DataFrame,
    identifiers: pl.DataFrame,
    sirene: pl.DataFrame,
) -> pl.DataFrame:
    """One row per aid of a company owning an industrial site; `site_id` null if no rule applies."""
    industrial = sites.filter(pl.col("is_industrial"))
    site_sirets = (
        identifiers.filter(pl.col("scheme") == "siret")
        .join(industrial.select("site_id"), on="site_id", how="semi")
        .select("site_id", pl.col("value").alias("siret"))
        .unique()
    )
    company_sites = (
        pl.concat([
            industrial.select("siren", "site_id"),
            site_sirets.select(pl.col("siret").str.slice(0, 9).alias("siren"), "site_id"),
        ])
        .drop_nulls()
        .unique()
    )  # fmt: skip
    commune = _folded("commune")
    site_place = industrial.select(
        "site_id",
        pl.when(commune.str.len_chars() >= MIN_COMMUNE_CHARS + 2).then(commune).alias("_commune"),
        pl.col("insee_code").alias("site_insee"),
        pl.col("lon").alias("site_lon"),
        pl.col("lat").alias("site_lat"),
    )
    place = sirene.select(
        "siret", pl.col("insee_code").alias("aid_insee"), pl.col("lon").alias("aid_lon"),
        pl.col("lat").alias("aid_lat"),
    ).unique(subset="siret")  # fmt: skip
    todo = (
        aids.filter(pl.col("siren").is_in(company_sites["siren"].implode()))
        .select("aid_id", "siren", "siret", _folded("purpose").fill_null("").alias("_purpose"))
        .join(place, on="siret", how="left")
    )
    cited = pl.col("_purpose").str.contains(pl.col("_commune"), literal=True).fill_null(False)
    gap = haversine_km(pl.col("site_lon"), pl.col("site_lat"), pl.col("aid_lon"), pl.col("aid_lat"))
    # The aid establishment (SIRENE) is at the site / known to be elsewhere.
    here = ((pl.col("aid_insee") == pl.col("site_insee")) | (gap <= SIRET_NEAR_KM)).fill_null(False)
    elsewhere = pl.col("aid_insee").is_not_null() & ~here
    links: list[pl.DataFrame] = []

    # 1. The purpose cites the commune of one of the company's sites.
    company = todo.join(company_sites, on="siren").join(site_place, on="site_id")
    links.append(_one_site(company.filter(cited), "siren_commune"))

    # 2. SIRET of the site; several sites with this SIRET stay unlinked.
    rest = todo.join(pl.concat(links), on="aid_id", how="anti")
    by_siret = (
        rest.join(site_sirets, on="siret", how="inner")
        .join(site_place, on="site_id")
        .filter(~elsewhere)
    )
    links.append(_one_site(by_siret, "siret"))
    done = pl.concat(links).select("aid_id").vstack(by_siret.select("aid_id")).unique()

    # 3-4. Where the aid establishment is; the company's only site.
    located = company.join(done, on="aid_id", how="anti")
    location_links = _one_site(located.filter(here), "siren_location")
    links.append(location_links)
    alone = located.join(location_links, on="aid_id", how="anti").filter(
        pl.col("site_id").count().over("aid_id") == 1
    )
    links.append(_one_site(alone.filter(~elsewhere), "siren_single_site"))

    linked = pl.concat(links).unique(subset="aid_id", keep="first", maintain_order=True)
    return (
        todo.select("aid_id", "siren")
        .join(linked, on="aid_id", how="left")
        .with_columns(pl.col("method").fill_null("company"))
        .select(list(LINK_SCHEMA))
        .cast(LINK_SCHEMA)
        .sort("site_id", "aid_id", nulls_last=True)
    )


def site_totals(site_aids: pl.DataFrame, aids: pl.DataFrame) -> pl.DataFrame:
    """Per site: `n_aids`, `aid_eur`, `aid_decarb_eur` (ADEME aids linked to the site)."""
    decarb = pl.col("aid_family").is_in(DECARBONISATION_FAMILIES)
    return (
        site_aids.filter(pl.col("site_id").is_not_null())
        .join(aids.select("aid_id", "amount_eur", "aid_family"), on="aid_id")
        .group_by("site_id")
        .agg(
            pl.len().cast(pl.Int32).alias("n_aids"),
            pl.col("amount_eur").sum().alias("aid_eur"),
            pl.col("amount_eur").filter(decarb).sum().alias("aid_decarb_eur"),
        )
    )
