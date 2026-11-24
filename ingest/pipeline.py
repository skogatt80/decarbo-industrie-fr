"""End-to-end run: fetch every source (degraded mode on failure), build, write.

A source that cannot be reached leaves its tables empty and is reported in the
`journal` table, the rest of the pipeline keeps going.
"""

from __future__ import annotations

import logging
from datetime import UTC, datetime

import httpx
import polars as pl

from . import referentials
from .build import aids as aid_links
from .build import perimeter, projects, warehouse
from .build import sites as build
from .config import Settings
from .http import Http, SourceUnavailable
from .sources import ademe_aides, eu_registry, georisques, irep, sirene

log = logging.getLogger(__name__)

SOURCES = ("eu_ets", "irep", "georisques", "sirene", "ademe")
JOURNAL_SCHEMA = {
    "source": pl.String,
    "status": pl.String,
    "rows": pl.Int64,
    "detail": pl.String,
    "run_at": pl.String,
}


def _empty(schema: dict) -> pl.DataFrame:
    return pl.DataFrame([], schema=schema)


def run(
    settings: Settings,
    skip: frozenset[str] = frozenset(),
    transport: httpx.BaseTransport | None = None,
) -> dict[str, pl.DataFrame]:
    """Fetch, build and write every table. `transport` lets tests mock the network."""
    unknown = skip - set(SOURCES)
    if unknown:
        raise ValueError(f"unknown sources to skip: {sorted(unknown)}")
    refs = referentials.load(settings.referentials_dir)
    run_at = datetime.now(UTC).isoformat(timespec="seconds")
    journal: list[dict] = []

    def note(source: str, status: str, rows: int, detail: str) -> None:
        journal.append(
            {"source": source, "status": status, "rows": rows, "detail": detail, "run_at": run_at}
        )
        log.info("[%s] %s — %s", source, status, detail)

    def unavailable(source: str, exc: Exception) -> None:
        log.warning("[%s] unavailable: %s", source, exc)
        note(source, "unavailable", 0, str(exc))

    ets_inst = _empty(eu_registry.INSTALLATION_SCHEMA)
    ets_annual = _empty(eu_registry.ANNUAL_SCHEMA)
    irep_etab = _empty(irep.ESTABLISHMENT_SCHEMA)
    irep_co2 = _empty(irep.CO2_SCHEMA)
    icpe = _empty(georisques.SCHEMA)
    sirene_df = _empty(sirene.SCHEMA)
    aids = _empty(ademe_aides.SCHEMA)

    with Http(settings, transport=transport) as http:
        if "eu_ets" in skip:
            note("eu_ets", "skipped", 0, "")
        else:
            try:
                ets_inst, ets_annual, detail = eu_registry.load(http)
                note("eu_ets", "ok", ets_inst.height, detail)
            except (SourceUnavailable, ValueError, KeyError) as exc:
                unavailable("eu_ets", exc)
        ets_inst = build.apply_aiot_overrides(ets_inst, refs.aiot_overrides)

        if "irep" in skip:
            note("irep", "skipped", 0, "")
        else:
            try:
                irep_etab, irep_co2, detail = irep.load(http, settings.irep_years)
                status = "partial" if "missing" in detail else "ok"
                note("irep", status, irep_etab.height, detail)
            except SourceUnavailable as exc:
                unavailable("irep", exc)

        aiots = build.candidate_aiots(ets_inst, irep_co2)
        if "georisques" in skip or not aiots:
            note("georisques", "skipped", 0, "" if aiots else "no AIOT code to look up")
        else:
            try:
                icpe, detail = georisques.lookup(http, aiots)
                note("georisques", "partial" if "unavailable" in detail else "ok", icpe.height,
                     detail)  # fmt: skip
            except SourceUnavailable as exc:
                unavailable("georisques", exc)

        sites = build.build_sites(ets_inst, ets_annual, irep_etab, irep_co2, icpe)

        if "ademe" in skip:
            note("ademe", "skipped", 0, "")
        else:
            try:
                aids, detail = ademe_aides.load(http)
                note("ademe", "ok", aids.height, detail)
            except (SourceUnavailable, ValueError) as exc:
                unavailable("ademe", exc)

        # SIRENE also locates the establishments that received an aid of a site's company.
        sirets = build.siret_candidates(sites)
        sirets += aid_links.sirets_to_locate(aids, sirets)
        if "sirene" in skip or not sirets:
            note("sirene", "skipped", 0, "" if "sirene" in skip else "no SIRET to look up")
        else:
            try:
                sirene_df, detail = sirene.fetch(http, sirets)
                note("sirene", "partial" if "unavailable" in detail else "ok", sirene_df.height,
                     detail)  # fmt: skip
            except SourceUnavailable as exc:
                unavailable("sirene", exc)

    sites = build.attach_sirene(sites, sirene_df)
    emissions = build.build_emissions(sites, ets_inst, ets_annual, irep_co2)
    sites = perimeter.classify(sites, emissions, refs, settings)
    identifiers = build.build_identifiers(sites, ets_inst, irep_etab, icpe)
    aids = aid_links.classify_aids(aids, refs)
    site_aids = aid_links.link_aids(aids, sites, identifiers, sirene_df)
    base = (
        perimeter.base_sites(sites, emissions)
        .join(aid_links.site_totals(site_aids, aids), on="site_id", how="left")
        .join(projects.site_columns(refs), on="site_id", how="left")
    )
    tables = {
        "sites": sites,
        "base_sites": base,
        "site_identifiers": identifiers,
        "site_aids": site_aids,
        "emissions": emissions,
        "allocations": build.build_allocations(ets_inst, ets_annual),
        "ets_installations": ets_inst,
        "irep_establishments": irep_etab,
        "georisques_icpe": icpe,
        "sirene_establishments": sirene_df,
        "ademe_aids": aids,
        "innovation_fund_projects": refs.innovation_fund,
        "top50_objectives": refs.top50_objectives,
        "journal": pl.DataFrame(journal, schema=JOURNAL_SCHEMA),
    }
    warehouse.write(tables, settings)
    return tables
