"""Coherence checks on curated tables (reference values: docs/sources.md)."""

from __future__ import annotations

import json
from pathlib import Path

import polars as pl

from .build.perimeter import PERIMETERS, TOP_REGIONAL

GAP_ALERT_KM = 5


# A blocked run is better than marts built from an empty or half-empty source.
REQUIRED_TABLES = ("sites", "base_sites", "emissions", "allocations")


def source_failures(tables: dict[str, pl.DataFrame]) -> list[str]:
    """Sources that could not be read at all during the last run (`journal`)."""
    journal = tables.get("journal")
    if journal is None:
        return ["no journal table"]
    down = journal.filter(pl.col("status") == "unavailable")
    return [f"source {r['source']} unavailable: {r['detail']}" for r in down.iter_rows(named=True)]


def table_failures(tables: dict[str, pl.DataFrame]) -> list[str]:
    """Missing or empty tables, and duplicated keys."""
    problems = [
        f"table {name} missing or empty"
        for name in REQUIRED_TABLES
        if name not in tables or tables[name].is_empty()
    ]
    if "sites" in tables and tables["sites"]["site_id"].is_duplicated().any():
        problems.append("duplicated site_id in sites")
    return problems


def _pct(part: int, whole: int) -> str:
    return f"{part}/{whole} ({100 * part / whole:.1f} %)" if whole else f"{part}/0"


def report(tables: dict[str, pl.DataFrame], region: str = "32") -> list[tuple[str, str]]:
    """List of (label, value) lines. `region` = INSEE region code for the regional focus."""
    sites = tables["sites"]
    emissions = tables["emissions"]
    lines: list[tuple[str, str]] = []

    ets = emissions.filter((pl.col("source") == "eu_ets") & (pl.col("status") == "verified"))
    if ets.height:
        last = int(ets["year"].max())
        last_year = ets.filter(pl.col("year") == last)
        active_ids = last_year["site_id"].unique()
        lines.append((f"EU ETS {last} verified emissions, stationary FR",
                      f"{last_year['value_t'].sum() / 1e6:.1f} Mt"))  # fmt: skip
        active = sites.filter(pl.col("site_id").is_in(active_ids.implode()))
        lines.append((f"ETS sites active in {last}", str(active.height)))
        lines.append(
            ("  ... matched to IREP via AIOT", _pct(active["in_irep"].sum(), active.height))
        )
        lines.append(
            ("  ... found in Géorisques", _pct(active["in_georisques"].sum(), active.height))
        )
        lines.append(("  ... with SIRET", _pct(active["siret"].is_not_null().sum(), active.height)))
        regional = active.filter(pl.col("region_code") == region)
        lines.append((f"ETS sites active in {last}, region {region}", str(regional.height)))

    irep = emissions.filter(pl.col("source") == "irep_co2_total")
    declared = irep.filter(pl.col("status") == "declared")
    if declared.height:
        last = int(declared["year"].max())
        last_year = declared.filter(pl.col("year") == last).join(
            sites.select("site_id", "region_code"), on="site_id", how="left"
        )
        regional = last_year.filter(pl.col("region_code") == region)
        lines.append((f"IREP {last} CO2 total emitters, FR", str(last_year.height)))
        lines.append((f"IREP {last} CO2 total emitters, region {region}",
                      f"{regional.height} ({regional['value_t'].sum() / 1e6:.1f} Mt)"))  # fmt: skip

    lines.append(("Sites (all years)", str(sites.height)))
    lines.append(("  ... ETS / IREP-only",
                  f"{sites['is_ets'].sum()} / {(~sites['is_ets']).sum()}"))  # fmt: skip
    lines.append(("  ... with coordinates", _pct(sites["lon"].is_not_null().sum(), sites.height)))
    # IREP and Géorisques points of a large plant are often 1-2 km apart (median 0.4 km,
    # 2026-10): only gaps beyond a few km point to a wrong coordinate.
    gap = sites.filter(pl.col("coord_gap_km") > GAP_ALERT_KM)
    lines.append((f"  ... IREP and Géorisques > {GAP_ALERT_KM} km apart", str(gap.height)))
    with_sirene = sites.filter(pl.col("admin_status").is_not_null())
    lines.append(("  ... with SIRENE attributes", _pct(with_sirene.height, sites.height)))
    lines.append(("  ... ... SIRET establishment away from the plant (head office?)",
                  _pct((with_sirene["siret_at_site"] == False).sum(), with_sirene.height)))  # noqa: E712  # fmt: skip

    if "perimeter" in sites.columns:
        in_perimeter = sites.filter(pl.col("perimeter").is_not_null())
        lines.append(("Perimeter FR: TOP 50 / TOP régional / ETS / hors ETS (active)",
                      _breakdown(in_perimeter)))  # fmt: skip
        regional = in_perimeter.filter(pl.col("region_code") == region)
        lines.append((f"Perimeter region {region}", _breakdown(regional)))
        conflicts = sites.filter(
            pl.col("filiere_conflict") & (pl.col("filiere_rule") != "override")
        )
        lines.append(("  ... NACE and EU ETS activity name different filières (NACE kept)",
                      str(conflicts.height)))  # fmt: skip

    aids, links = tables.get("ademe_aids"), tables.get("site_aids")
    if aids is not None and links is not None and links.height:
        linked = links.join(aids.select("aid_id", "amount_eur"), on="aid_id")
        lines.append(("ADEME aids to companies owning an industrial site", _meur(linked)))
        for method, group in sorted(linked.group_by("method"), key=lambda g: -g[1].height):
            lines.append((f"  ... {method[0]}", _meur(group)))
        decarb = aids.filter(pl.col("aid_family") == "Décarbonation de l'industrie")
        with_lever = decarb.filter(pl.col("lever").is_not_null())
        share = with_lever["amount_eur"].sum() / decarb["amount_eur"].sum() if decarb.height else 0
        lines.append(
            ("  ... industrial decarbonisation aids with a lever (amount)", f"{share:.0%}")
        )

    fund = tables.get("innovation_fund_projects")
    if fund is not None and fund.height:
        attributed = fund.filter(pl.col("site_id").is_not_null())
        grant = attributed["grant_meur"].sum()
        lines.append(("Innovation Fund projects (France): attributed to a site",
                      f"{attributed.height}/{fund.height}, {grant:.0f} M€"))  # fmt: skip

    if "base_sites" in tables:
        lines.append(("Base_sites rows", str(tables["base_sites"].height)))

    journal = tables.get("journal")
    if journal is not None:
        for row in journal.iter_rows(named=True):
            lines.append((f"source {row['source']}", f"{row['status']} — {row['detail']}"))
    return lines


def _meur(frame: pl.DataFrame) -> str:
    return f"{frame.height} aids, {frame['amount_eur'].sum() / 1e6:.0f} M€"


def _breakdown(frame: pl.DataFrame) -> str:
    counts = dict(frame.group_by("perimeter").len().iter_rows())
    parts = " / ".join(str(counts.get(p, 0)) for p in PERIMETERS)
    return f"{parts} ({frame['active'].sum()} active)"


# Labels of the internal Excel that differ from ours.
_INTERNAL_PERIMETERS = {"TOP 40 régional": TOP_REGIONAL}


def private_comparison(tables: dict[str, pl.DataFrame], path: Path) -> list[tuple[str, str]]:
    """Our counts next to the internal reference counts of `prive/` (local output only)."""
    reference = json.loads(path.read_text(encoding="utf-8"))
    sites = tables["sites"].filter(
        (pl.col("region_code") == reference["region_code"]) & pl.col("perimeter").is_not_null()
    )
    lines: list[tuple[str, str]] = []
    perimeters = dict(sites.group_by("perimeter").len().iter_rows())
    for label, theirs in reference.get("perimeter_counts", {}).items():
        ours = perimeters.get(_INTERNAL_PERIMETERS.get(label, label), 0)
        lines.append((f"  {label}", f"{ours} (internal {theirs})"))
    filieres = dict(sites.group_by("filiere").len().iter_rows())
    internal = reference.get("filiere_counts", {})
    for label in sorted(set(filieres) | set(internal)):
        lines.append(
            (f"  {label}", f"{filieres.get(label, 0)} (internal {internal.get(label, 0)})")
        )
    return lines
