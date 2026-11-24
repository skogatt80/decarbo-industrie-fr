"""Public `Base_sites`: filière, carbon leakage, inventory sector, perimeter, yearly series.

Rules (docs/data-model.md, referentiels/*.csv):
  - filière: manual override (filiere_overrides.csv), otherwise the NACE of the plant's
    establishment when it names an industry, otherwise the EU ETS activity, otherwise the
    E-PRTR activity declared to IREP, otherwise the NACE rule, otherwise "Autre";
    `filiere_conflict` flags sites whose NACE and EU ETS activity name different filières;
  - industrial site: a named filière other than Énergie and Déchets, or "Autre" with a NACE
    of the industry sector of the territorial GHG inventory;
  - series and reference emissions: verified EU ETS for ETS sites, declared IREP CO2 total
    otherwise; the reference year is the latest EU ETS year, `active` = emitting that year;
  - perimeter, among industrial sites emitting in the last `perimeter_window_years` (closed
    sites stay, flagged by `active`): "TOP 50 national" (contracts list, whatever the
    activity), then "TOP régional" (largest active emitters of each region, each region
    keeping the same share of its active sites as the TOP 40 of the reference region), then
    "Industriel soumis à l'ETS", then "Hors ETS".
"""

from __future__ import annotations

import polars as pl

from ..config import Settings
from ..referentials import Referentials

TOP50 = "TOP 50 national"
TOP_REGIONAL = "TOP régional"
ETS = "Industriel soumis à l'ETS"
NON_ETS = "Hors ETS"
PERIMETERS = [TOP50, TOP_REGIONAL, ETS, NON_ETS]

INDUSTRY_SECTOR = "Industrie hors Energie"
OTHER = "Autre"
# ETS activities that say nothing about the sector (fuel combustion; phase 1-2 code).
GENERIC_ETS_ACTIVITIES = [1, 20]
# Filières out of the industrial perimeter.
NON_INDUSTRIAL_FILIERES = ["Énergie", "Déchets"]
FIRST_SERIES_YEAR = 2008


def _digits(code: pl.Expr) -> pl.Expr:
    return code.str.replace_all(r"[^0-9]", "")


def _eprtr(code: pl.Expr) -> pl.Expr:
    """E-PRTR activity "8.(b).(ii)" -> "8.b.ii." (the rule code format)."""
    return code.str.to_lowercase().str.replace_all(r"[()\s]", "").str.strip_chars(".") + "."


def longest_prefix(codes: pl.Expr, rules: pl.DataFrame, value: str) -> pl.Expr:
    """Value of the rule whose `code` is the longest prefix of `codes` (digits), else null."""
    out = pl.lit(None, dtype=pl.String)
    for length in sorted(set(rules["code"].str.len_chars().to_list()), reverse=True):
        level = rules.filter(pl.col("code").str.len_chars() == length)
        mapping = dict(level.select("code", value).iter_rows())
        prefix = codes.str.slice(0, length)
        out = pl.coalesce(out, prefix.replace_strict(mapping, default=None, return_dtype=pl.String))
    return out


def add_classifications(sites: pl.DataFrame, refs: Referentials) -> pl.DataFrame:
    """Add `filiere`, `filiere_rule`, `filiere_conflict`, `inventory_sector`,
    `carbon_leakage`, `is_industrial`."""
    rules = refs.filiere_rules
    forced_map = dict(refs.filiere_overrides.select("site_id", "filiere").iter_rows())
    forced = pl.col("site_id").replace_strict(forced_map, default=None, return_dtype=pl.String)
    ets_rules = rules.filter(pl.col("scheme") == "ets_activity")
    ets_map = dict(ets_rules.select("code", "filiere").iter_rows())
    # The NACE is used only when the SIRET is the plant's own establishment (not a head office).
    nace = pl.when(pl.col("siret_at_site").fill_null(True)).then(_digits(pl.col("naf")))
    by_nace = longest_prefix(nace, rules.filter(pl.col("scheme") == "nace"), "filiere")
    eprtr_rules = rules.filter(pl.col("scheme") == "eprtr")
    by_eprtr = longest_prefix(_eprtr(pl.col("eprtr_activity")), eprtr_rules, "filiere")
    by_ets = (
        pl.col("ets_activity_code")
        .cast(pl.String)
        .replace_strict(ets_map, default=None, return_dtype=pl.String)
    )
    # The NACE wins when it names an industry.
    nace_first = by_nace.is_not_null() & ~by_nace.is_in(NON_INDUSTRIAL_FILIERES)
    leakage = refs.nace_fuite_carbone
    listed = leakage.filter(pl.col("level") == "nace4")["code"].implode()
    partly = leakage.filter(pl.col("level") == "prodcom")["code"].str.slice(0, 4).implode()
    nace4 = nace.str.slice(0, 4)
    return sites.with_columns(
        pl.when(forced.is_not_null()).then(forced)
        .when(nace_first).then(by_nace)
        .when(by_ets.is_not_null()).then(by_ets)
        .when(by_eprtr.is_not_null()).then(by_eprtr)
        .when(by_nace.is_not_null()).then(by_nace)
        .otherwise(pl.lit(OTHER))
        .alias("filiere"),
        pl.when(forced.is_not_null()).then(pl.lit("override"))
        .when(nace_first).then(pl.lit("nace"))
        .when(by_ets.is_not_null()).then(pl.lit("ets_activity"))
        .when(by_eprtr.is_not_null()).then(pl.lit("eprtr"))
        .when(by_nace.is_not_null()).then(pl.lit("nace"))
        .otherwise(pl.lit("default"))
        .alias("filiere_rule"),
        (by_nace != by_ets).fill_null(False).alias("filiere_conflict"),
        longest_prefix(nace, refs.nace_inventory_sector, "sector").alias("inventory_sector"),
        # True: NACE class listed; null: only some of its products are (Prodcom), or no NACE
        # of the plant's establishment; False: not listed.
        pl.when(nace4.is_null() | (nace4.str.len_chars() < 4)).then(None)
        .when(nace4.is_in(listed)).then(True)
        .when(nace4.is_in(partly)).then(None)
        .otherwise(False)
        .alias("carbon_leakage"),
    ).with_columns(
        (
            ~pl.col("filiere").is_in(NON_INDUSTRIAL_FILIERES)
            & ((pl.col("filiere") != OTHER)
               | (pl.col("inventory_sector") == INDUSTRY_SECTOR).fill_null(False))
        ).alias("is_industrial"),
    )  # fmt: skip


def site_series(sites: pl.DataFrame, emissions: pl.DataFrame) -> pl.DataFrame:
    """Yearly emissions per site (t): verified EU ETS for ETS sites, IREP CO2 total otherwise."""
    source = sites.select(
        "site_id",
        pl.when(pl.col("is_ets"))
        .then(pl.lit("eu_ets"))
        .otherwise(pl.lit("irep_co2_total"))
        .alias("source"),
    )
    numeric = emissions.filter(pl.col("status").is_in(["verified", "declared"]))
    return (
        numeric.join(source, on=["site_id", "source"], how="inner")
        .group_by("site_id", "source", "year")
        .agg(pl.col("value_t").sum())
        .sort("site_id", "year")
    )


def add_reference_emissions(sites: pl.DataFrame, series: pl.DataFrame) -> pl.DataFrame:
    """Add `ges_source`, `ref_year`, `ref_emissions_t`, `last_emission_year`, `active`."""
    ets_years = series.filter(pl.col("source") == "eu_ets")["year"]
    ref_year = ets_years.max() if ets_years.len() else series["year"].max()
    at_ref = series.filter(pl.col("year") == ref_year if ref_year is not None else pl.lit(False))
    at_ref = at_ref.select("site_id", pl.col("value_t").alias("ref_emissions_t"))
    last = (
        series.filter(pl.col("value_t") > 0)
        .group_by("site_id")
        .agg(pl.col("year").max().cast(pl.Int32).alias("last_emission_year"))
    )
    return (
        sites.join(at_ref, on="site_id", how="left")
        .join(last, on="site_id", how="left")
        .with_columns(
            pl.when(pl.col("is_ets"))
            .then(pl.lit("eu_ets"))
            .otherwise(pl.lit("irep_co2_total"))
            .alias("ges_source"),
            pl.lit(ref_year, dtype=pl.Int32).alias("ref_year"),
            # active = emitting in the reference year
            (pl.col("ref_emissions_t") > 0).fill_null(False).alias("active"),
        )
    )


def regional_top_sizes(universe: pl.DataFrame, settings: Settings) -> dict[str, int]:
    """N per region: same share of the region's active sites as the reference TOP N."""
    counts = dict(
        universe.filter(pl.col("region_code").is_not_null())
        .group_by("region_code")
        .len()
        .iter_rows()
    )
    reference = counts.get(settings.top_regional_ref_region)
    if not reference:
        return {}
    share = settings.top_regional_ref_size / reference
    return {region: max(1, int(n * share + 0.5)) for region, n in counts.items()}


def add_perimeter(sites: pl.DataFrame, refs: Referentials, settings: Settings) -> pl.DataFrame:
    """Add `perimeter`, `regional_rank` and `regional_top_n` (needs reference emissions)."""
    recent = pl.col("last_emission_year") > pl.col("ref_year") - settings.perimeter_window_years
    in_universe = pl.col("is_industrial") & recent.fill_null(False)
    ranked_pool = in_universe & pl.col("active")
    sizes = regional_top_sizes(sites.filter(ranked_pool), settings)
    ranked = sites.with_columns(
        pl.when(ranked_pool & pl.col("region_code").is_not_null())
        .then(
            pl.col("ref_emissions_t")
            .rank("ordinal", descending=True)
            .over(pl.col("region_code"), ranked_pool)
        )
        .cast(pl.Int32)
        .alias("regional_rank"),
        pl.col("region_code")
        .replace_strict(sizes, default=None, return_dtype=pl.Int32)
        .alias("regional_top_n"),
    )
    is_top50 = pl.col("site_id").is_in(refs.top50["site_id"].implode())
    return ranked.with_columns(
        pl.when(is_top50).then(pl.lit(TOP50))
        .when(ranked_pool & (pl.col("regional_rank") <= pl.col("regional_top_n")))
        .then(pl.lit(TOP_REGIONAL))
        .when(in_universe & pl.col("is_ets")).then(pl.lit(ETS))
        .when(in_universe).then(pl.lit(NON_ETS))
        .alias("perimeter"),
    )  # fmt: skip


def classify(
    sites: pl.DataFrame, emissions: pl.DataFrame, refs: Referentials, settings: Settings
) -> pl.DataFrame:
    """Every Base_sites attribute added to the site table."""
    series = site_series(sites, emissions)
    classified = add_reference_emissions(add_classifications(sites, refs), series)
    return add_perimeter(classified, refs, settings)


BASE_COLUMNS = [
    "site_id", "name", "company", "siret", "commune", "insee_code", "department", "region_code",
    "lon", "lat", "perimeter", "regional_rank", "regional_top_n", "filiere", "filiere_rule",
    "carbon_leakage", "inventory_sector", "naf", "ets_activity", "is_ets", "ets_open",
    "employee_band", "active", "last_emission_year", "ges_source", "ref_year",
    "ref_emissions_t",
]  # fmt: skip


def base_sites(sites: pl.DataFrame, emissions: pl.DataFrame) -> pl.DataFrame:
    """Perimeter sites in the layout of the original Base_sites: one `ges_<year>` per year."""
    in_perimeter = sites.filter(pl.col("perimeter").is_not_null())
    series = site_series(in_perimeter, emissions).filter(pl.col("year") >= FIRST_SERIES_YEAR)
    years = sorted(series["year"].unique().to_list())
    wide = (
        series.with_columns(
            pl.concat_str([pl.lit("ges_"), pl.col("year").cast(pl.String)]).alias("col")
        )
        .pivot(on="col", index="site_id", values="value_t")
        .select("site_id", *[pl.col(f"ges_{y}") for y in years])
        if series.height
        else pl.DataFrame(schema={"site_id": pl.String})
    )
    order = pl.col("perimeter").replace_strict(
        {p: i for i, p in enumerate(PERIMETERS)}, return_dtype=pl.Int8
    )
    return (
        in_perimeter.select(BASE_COLUMNS)
        .join(wide, on="site_id", how="left")
        .sort(order, pl.col("ref_emissions_t"), descending=[False, True], nulls_last=True)
    )
