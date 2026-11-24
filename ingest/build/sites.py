"""Site master table, identifier crosswalk, long emissions and free allocations.

Site universe = French stationary EU ETS installations + IREP establishments that
declared a numeric CO2 total at least once. Site key (`site_id`) = AIOT code; the two
or so ETS installations without a numeric permit get `eutl-<installation_id>`.
Several ETS installations may share one AIOT (they are aggregated on the site).

Attribute precedence: IREP (latest year) > Géorisques > EU registry > SIRENE.
"""

from __future__ import annotations

import polars as pl

from ..geo import DEPARTMENT_TO_REGION, haversine_km
from ..sources.eu_registry import STATIONARY_ACCOUNT

NON_STATIONARY_ACTIVITIES = [10, 50]  # aviation, maritime
# Beyond this distance (and in another commune), the SIRET's establishment is not the plant:
# often the head office (~90 sites more than 50 km away, 2026-10).
SIRET_NEAR_KM = 5

IDENTIFIER_SCHEMA = {
    "site_id": pl.String,
    "scheme": pl.String,
    "value": pl.String,
    "source": pl.String,
    "method": pl.String,
}
EMISSION_SCHEMA = {
    "site_id": pl.String,
    "source": pl.String,
    "source_id": pl.String,
    "year": pl.Int32,
    "value_t": pl.Float64,
    "status": pl.String,
}


def apply_aiot_overrides(ets_installations: pl.DataFrame, overrides: pl.DataFrame) -> pl.DataFrame:
    """Give an AIOT to installations whose permit is not one (referentiels/aiot_overrides.csv).

    Adds `aiot_method`: `permit_identifier` or `manual_override`.
    """
    mapping = dict(overrides.select("installation_id", "aiot").iter_rows())
    forced = pl.col("installation_id").replace_strict(mapping, default=None, return_dtype=pl.String)
    return ets_installations.with_columns(
        pl.when(forced.is_not_null())
        .then(pl.lit("manual_override"))
        .when(pl.col("aiot").is_not_null())
        .then(pl.lit("permit_identifier"))
        .alias("aiot_method"),
        pl.coalesce(forced, pl.col("aiot")).alias("aiot"),
    )


def stationary_installations(ets_installations: pl.DataFrame) -> pl.DataFrame:
    """Stationary installations with their `site_id`."""
    is_stationary = pl.col("account_type") == STATIONARY_ACCOUNT
    unknown_type = pl.col("account_type").is_null() & ~pl.col("activity_code").is_in(
        NON_STATIONARY_ACTIVITIES
    )
    return ets_installations.filter(is_stationary | unknown_type).with_columns(
        pl.coalesce(
            pl.col("aiot"), pl.concat_str([pl.lit("eutl-"), pl.col("installation_id")])
        ).alias("site_id")
    )


def irep_emitters(irep_co2: pl.DataFrame) -> pl.DataFrame:
    """AIOT codes with at least one numeric CO2 total, and the last such year."""
    return (
        irep_co2.filter((pl.col("kind") == "total") & pl.col("value_t").is_not_null())
        .group_by("aiot")
        .agg(pl.col("year").max().alias("irep_last_co2_year"))
    )


def candidate_aiots(ets_installations: pl.DataFrame, irep_co2: pl.DataFrame) -> list[str]:
    ets = stationary_installations(ets_installations)["aiot"].drop_nulls()
    return sorted(set(ets.to_list()) | set(irep_emitters(irep_co2)["aiot"].to_list()))


def _ets_sites(ets_installations: pl.DataFrame, ets_annual: pl.DataFrame) -> pl.DataFrame:
    totals = ets_annual.group_by("installation_id").agg(
        pl.col("verified_t").sum().alias("cumulated_t"),
        pl.col("year").filter(pl.col("verified_t").is_not_null()).max().alias("last_year"),
    )
    installations = stationary_installations(ets_installations).join(
        totals, on="installation_id", how="left"
    )
    # The largest emitter of the site gives its ETS name and main activity.
    return (
        installations.sort("cumulated_t", descending=True, nulls_last=True)
        .group_by("site_id", maintain_order=True)
        .agg(
            pl.col("aiot").first(),
            pl.col("installation_name").first().alias("ets_name"),
            pl.col("activity_code").first().alias("ets_activity_code"),
            pl.col("activity_label").first().alias("ets_activity"),
            pl.len().cast(pl.Int32).alias("n_ets_installations"),
            pl.col("is_open").any().alias("ets_open"),
            pl.col("closure_date").max().alias("last_closure"),
            pl.col("last_year").max().cast(pl.Int32).alias("ets_last_verified_year"),
        )
        .with_columns(
            pl.when(~pl.col("ets_open")).then(pl.col("last_closure")).alias("ets_closure_date")
        )
        .drop("last_closure")
    )


def _department_from_insee(insee: pl.Expr) -> pl.Expr:
    return (
        pl.when(insee.str.len_chars() != 5)
        .then(None)
        .when(insee.str.starts_with("97"))
        .then(insee.str.slice(0, 3))
        .otherwise(insee.str.slice(0, 2))
    )


def build_sites(
    ets_installations: pl.DataFrame,
    ets_annual: pl.DataFrame,
    irep_establishments: pl.DataFrame,
    irep_co2: pl.DataFrame,
    icpe: pl.DataFrame,
) -> pl.DataFrame:
    """Site master table, before SIRENE enrichment (see `attach_sirene`)."""
    ets = _ets_sites(ets_installations, ets_annual)
    emitters = irep_emitters(irep_co2)
    universe = pl.concat(
        [
            ets.select("site_id", "aiot"),
            emitters.select(pl.col("aiot").alias("site_id"), "aiot"),
        ]
    ).unique(subset="site_id", keep="first", maintain_order=True)

    irep_latest = (
        irep_establishments.sort("year")
        .group_by("aiot", maintain_order=True)
        .last()
        .select(
            "aiot",
            *[
                pl.col(c).alias(f"irep_{c}")
                for c in ("name", "siret", "address", "postal_code", "insee_code", "commune",
                          "department", "ape", "eprtr_activity")
            ],
        )
    )  # fmt: skip
    irep_coords = (
        irep_establishments.filter(pl.col("lon").is_not_null())
        .sort("year")
        .group_by("aiot", maintain_order=True)
        .last()
        .select("aiot", pl.col("lon").alias("irep_lon"), pl.col("lat").alias("irep_lat"))
    )
    icpe_attrs = icpe.unique(subset="aiot", keep="first").select(
        "aiot",
        pl.lit(True).alias("in_georisques"),
        *[pl.col(c).alias(f"icpe_{c}") for c in icpe.columns if c != "aiot"],
    )

    sites = (
        universe.join(ets.drop("aiot"), on="site_id", how="left")
        .join(irep_latest, on="aiot", how="left")
        .join(irep_coords, on="aiot", how="left")
        .join(emitters, on="aiot", how="left")
        .join(icpe_attrs, on="aiot", how="left")
    )
    ape = pl.col("irep_ape")
    naf_from_ape = (
        pl.when((ape.str.len_chars() == 5) & ~ape.str.contains(r"\.", literal=False))
        .then(pl.concat_str([ape.str.slice(0, 2), pl.lit("."), ape.str.slice(2)]))
        .otherwise(ape)
    )
    insee = pl.coalesce("irep_insee_code", "icpe_insee_code")
    department = pl.coalesce("irep_department", _department_from_insee(insee))
    return sites.with_columns(
        pl.coalesce("irep_siret", "icpe_siret").alias("siret"),
        pl.coalesce("irep_name", "icpe_name", "ets_name").alias("name"),
        pl.coalesce("irep_address", "icpe_address").alias("address"),
        pl.coalesce("irep_postal_code", "icpe_postal_code").alias("postal_code"),
        insee.alias("insee_code"),
        pl.coalesce("irep_commune", "icpe_commune").alias("commune"),
        department.alias("department"),
        department.replace_strict(DEPARTMENT_TO_REGION, default=None, return_dtype=pl.String).alias(
            "region_code"
        ),
        pl.col("n_ets_installations").is_not_null().alias("is_ets"),
        pl.col("irep_name").is_not_null().alias("in_irep"),
        pl.col("in_georisques").fill_null(False),
        naf_from_ape.alias("irep_naf"),
    ).select(
        "site_id", "aiot", "siret", pl.col("siret").str.slice(0, 9).alias("siren"),
        "irep_siret", "icpe_siret", "name",
        "address", "postal_code", "insee_code", "commune", "department", "region_code",
        "irep_lon", "irep_lat", pl.col("icpe_lon"), pl.col("icpe_lat"),
        "is_ets", "n_ets_installations", "ets_name", "ets_activity_code", "ets_activity",
        "ets_open", "ets_closure_date", "ets_last_verified_year",
        "in_irep", "irep_last_co2_year", pl.col("irep_eprtr_activity").alias("eprtr_activity"),
        "irep_naf", "in_georisques",
        pl.col("icpe_regime").alias("icpe_regime"), pl.col("icpe_ied").alias("ied"),
        pl.col("icpe_seveso_status").alias("seveso_status"),
        pl.col("icpe_activity_status").alias("icpe_activity_status"),
        pl.col("icpe_inspection_service").alias("inspection_service"),
    )  # fmt: skip


def siret_candidates(sites: pl.DataFrame) -> list[str]:
    """Every SIRET that may be the plant's establishment (declared in IREP or Géorisques)."""
    values = pl.concat([sites["irep_siret"], sites["icpe_siret"]]).drop_nulls().unique()
    return sorted(values.to_list())


def attach_sirene(sites: pl.DataFrame, sirene: pl.DataFrame) -> pl.DataFrame:
    """Choose the SIRET, add SIRENE attributes and final coordinates, run the location checks.

    `coord_gap_km` compares the two sources that locate the plant itself (IREP, Géorisques).
    `siret_gap_km` is the distance from the plant to the SIRET's establishment: the declared
    SIRET is sometimes the head office, whose SIRENE attributes then describe another
    establishment (`siret_at_site` = False; its coordinates are never used for the site).
    The SIRET kept is, among the IREP and Géorisques ones, the first at the plant, then the
    first that cannot be checked, then the declared one (IREP before Géorisques each time).
    """
    attrs = sirene.unique(subset="siret", keep="first").select(
        pl.col("siret").alias("candidate"),
        pl.col("naf").alias("sirene_naf"),
        "naf25",
        "employee_band",
        "employee_band_year",
        "admin_status",
        pl.col("company_name").alias("company"),
        pl.col("insee_code").alias("sirene_insee"),
        pl.col("lon").alias("sirene_lon"),
        pl.col("lat").alias("sirene_lat"),
    )
    has = {s: pl.col(f"{s}_lon").is_not_null() & pl.col(f"{s}_lat").is_not_null() for s in
           ("irep", "icpe", "sirene")}  # fmt: skip
    plant_lon = pl.when(has["irep"]).then(pl.col("irep_lon")).otherwise(pl.col("icpe_lon"))
    plant_lat = pl.when(has["irep"]).then(pl.col("irep_lat")).otherwise(pl.col("icpe_lat"))
    same_commune = pl.col("sirene_insee") == pl.col("insee_code")
    near = pl.col("siret_gap_km") <= SIRET_NEAR_KM
    use_sirene = has["sirene"] & pl.col("siret_at_site").fill_null(True)
    location = ["insee_code", "irep_lon", "irep_lat", "icpe_lon", "icpe_lat"]
    chosen = (
        pl.concat([
            sites.select("site_id", pl.col(f"{src}_siret").alias("candidate"),
                         pl.lit(label).alias("siret_source"))
            for src, label in (("irep", "irep"), ("icpe", "georisques"))
        ])
        .filter(pl.col("candidate").is_not_null())
        .unique(subset=["site_id", "candidate"], keep="first", maintain_order=True)
        .join(sites.select("site_id", *location), on="site_id")
        .join(attrs, on="candidate", how="left")
        .with_columns(
            haversine_km(plant_lon, plant_lat, pl.col("sirene_lon"), pl.col("sirene_lat"))
            .round(2).alias("siret_gap_km"),
        )
        .with_columns(
            # True on any positive evidence (same commune or near), False on negative evidence
            # only, null when neither the commune nor the distance can be compared.
            pl.when(same_commune | near).then(True)
            .when(same_commune.is_not_null() | near.is_not_null()).then(False)
            .alias("siret_at_site"),
        )
        .with_columns(
            pl.when(pl.col("siret_at_site")).then(0)
            .when(pl.col("siret_at_site").is_null()).then(1)
            .otherwise(2).alias("rank"),
        )
        .sort("site_id", "rank", maintain_order=True)
        .group_by("site_id", maintain_order=True)
        .first()
        .drop(*location, "rank")
        .rename({"candidate": "siret"})
    )  # fmt: skip
    return (
        sites.drop("siret", "siren", "irep_siret", "icpe_siret")
        .join(chosen, on="site_id", how="left")
        .with_columns(
            pl.col("siret").str.slice(0, 9).alias("siren"),
            haversine_km(pl.col("irep_lon"), pl.col("irep_lat"), pl.col("icpe_lon"),
                         pl.col("icpe_lat")).round(2).alias("coord_gap_km"),
            pl.coalesce("sirene_naf", "irep_naf").alias("naf"),
            pl.when(has["irep"]).then(pl.lit("irep"))
            .when(has["icpe"]).then(pl.lit("georisques"))
            .when(use_sirene).then(pl.lit("sirene"))
            .alias("coord_source"),
            pl.when(has["irep"] | has["icpe"]).then(plant_lon)
            .when(use_sirene).then(pl.col("sirene_lon"))
            .alias("lon"),
            pl.when(has["irep"] | has["icpe"]).then(plant_lat)
            .when(use_sirene).then(pl.col("sirene_lat"))
            .alias("lat"),
        )
        .drop("irep_lon", "irep_lat", "icpe_lon", "icpe_lat", "sirene_lon", "sirene_lat",
              "sirene_insee", "sirene_naf", "irep_naf")
        .select("site_id", "aiot", "siret", "siren", "siret_source", "company", pl.exclude(
            "site_id", "aiot", "siret", "siren", "siret_source", "company"))
    )  # fmt: skip


def build_identifiers(
    sites: pl.DataFrame,
    ets_installations: pl.DataFrame,
    irep_establishments: pl.DataFrame,
    icpe: pl.DataFrame,
) -> pl.DataFrame:
    """Crosswalk site_id -> every identifier seen, with the source that carries it."""
    ets = stationary_installations(ets_installations)
    irep_rows = irep_establishments.select(pl.col("aiot").alias("site_id"), "aiot", "siret").join(
        sites.select("site_id"), on="site_id", how="semi"
    )
    icpe_rows = icpe.join(sites.select("site_id", "aiot"), on="aiot", how="inner")
    overridden = pl.col("aiot_method") == "manual_override"
    ets_method = (
        pl.when(overridden)
        .then(pl.lit("manual_override"))
        .when(pl.col("aiot").is_not_null())
        .then(pl.lit("permit_identifier_is_aiot"))
        .otherwise(pl.lit("no_numeric_permit"))
    )
    from_permit = ets.filter(pl.col("aiot").is_not_null() & ~overridden)
    parts = [
        _ids(ets, "eu_ets_installation", "installation_id", "eu_registry", ets_method),
        _ids(ets, "eu_ets_permit", "permit_id", "eu_registry", "as_published"),
        _ids(from_permit, "aiot", "aiot", "eu_registry", "permit_identifier_zfill10"),
        _ids(ets.filter(overridden), "aiot", "aiot", "aiot_overrides", "manual_override"),
        _ids(sites.filter(pl.col("in_irep")), "aiot", "aiot", "irep", "irep_identifiant"),
        _ids(icpe_rows, "aiot", "aiot", "georisques", "codeAIOT"),
        _ids(irep_rows, "siret", "siret", "irep", "irep_numero_siret"),
        _ids(icpe_rows, "siret", "siret", "georisques", "api_siret"),
    ]
    return (
        pl.concat(parts)
        .filter(pl.col("value").is_not_null())
        .unique(maintain_order=True)
        .sort("site_id", "scheme", "source")
    )


def _ids(
    frame: pl.DataFrame, scheme: str, column: str, source: str, method: str | pl.Expr
) -> pl.DataFrame:
    """Rows of the identifier crosswalk taken from one column of one source."""
    return frame.select(
        "site_id",
        pl.lit(scheme).alias("scheme"),
        pl.col(column).alias("value"),
        pl.lit(source).alias("source"),
        (pl.lit(method) if isinstance(method, str) else method).alias("method"),
    ).cast(IDENTIFIER_SCHEMA)


def build_emissions(
    sites: pl.DataFrame,
    ets_installations: pl.DataFrame,
    ets_annual: pl.DataFrame,
    irep_co2: pl.DataFrame,
) -> pl.DataFrame:
    """Long emissions table: one row per site, source, source record and year (t CO2e)."""
    ets_ids = stationary_installations(ets_installations).select("installation_id", "site_id")
    ets = (
        ets_annual.join(ets_ids, on="installation_id", how="inner")
        .filter(pl.col("verified_t").is_not_null() | (pl.col("verified_status") == "excluded"))
        .select(
            "site_id", pl.lit("eu_ets").alias("source"),
            pl.col("installation_id").alias("source_id"), "year",
            pl.col("verified_t").alias("value_t"),
            pl.when(pl.col("verified_t").is_not_null()).then(pl.lit("verified"))
            .otherwise(pl.lit("excluded")).alias("status"),
        )
    )  # fmt: skip
    irep = (
        irep_co2.join(sites.select(pl.col("aiot")), on="aiot", how="semi")
        .filter(pl.col("value_t").is_not_null() | pl.col("below_threshold"))
        .select(
            pl.col("aiot").alias("site_id"),
            pl.concat_str([pl.lit("irep_co2_"), pl.col("kind")]).alias("source"),
            pl.col("aiot").alias("source_id"), "year", "value_t",
            pl.when(pl.col("value_t").is_not_null()).then(pl.lit("declared"))
            .otherwise(pl.lit("below_threshold")).alias("status"),
        )
    )  # fmt: skip
    return pl.concat([ets.cast(EMISSION_SCHEMA), irep.cast(EMISSION_SCHEMA)]).sort(
        "site_id", "source", "source_id", "year"
    )


def build_allocations(ets_installations: pl.DataFrame, ets_annual: pl.DataFrame) -> pl.DataFrame:
    """Free allocation per installation and year (t), with the site it belongs to."""
    ets_ids = stationary_installations(ets_installations).select("installation_id", "site_id")
    parts = ["allocation_t", "allocation_reserve_t", "allocation_transitional_t"]
    return (
        ets_annual.join(ets_ids, on="installation_id", how="inner")
        .filter(pl.any_horizontal(pl.col(parts).is_not_null()))
        .select(
            "site_id",
            "installation_id",
            "year",
            *parts,
            pl.sum_horizontal(parts).alias("free_allocation_t"),
        )  # fmt: skip
        .sort("site_id", "installation_id", "year")
    )
