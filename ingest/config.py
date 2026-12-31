"""Runtime settings: paths, network behaviour, default scope.

Every value can be overridden from the CLI; `DECARBO_DATA_DIR` and `DECARBO_OFFLINE`
are read from the environment so tests and CI can redirect the data folder.
"""

from __future__ import annotations

import os
from dataclasses import dataclass, replace
from pathlib import Path

PROJECT_ROOT = Path(__file__).resolve().parent.parent


def _env_flag(name: str) -> bool:
    return os.environ.get(name, "").strip().lower() in {"1", "true", "yes", "on"}


@dataclass(frozen=True)
class Settings:
    data_dir: Path = PROJECT_ROOT / "data"
    # Offline: never touch the network, only read the local cache.
    offline: bool = False
    # A cached download older than this is fetched again (stale copy kept as fallback).
    cache_days: float = 30
    timeout_s: float = 120.0
    max_tries: int = 3
    # Minimum interval between two request starts, all threads together (rate limiting:
    # 0.15 s keeps under the 7 calls/s of recherche-entreprises).
    pause_s: float = 0.15
    # Parallel calls to per-key APIs (Géorisques, recherche-entreprises: 7 calls/s max).
    api_workers: int = 4
    user_agent: str = "decarbo-industrie-fr/0.1 (open-data ingestion)"
    # IREP yearly archives to load (schema verified stable over 2008-2025).
    irep_years: tuple[int, ...] = tuple(range(2008, 2026))
    # EU registry code kept from the EU-wide ETS file.
    country: str = "FR"
    # Versioned reference tables (TOP 50, overrides, NACE rules).
    referentials_dir: Path = PROJECT_ROOT / "referentiels"
    # Optional internal data (gitignored, zone: local): only compared locally, never output.
    private_dir: Path = PROJECT_ROOT / "prive"
    # Regional TOP: each region keeps the same share of its active industrial emitters as
    # the TOP 40 of the reference region (Hauts-de-France in the original dashboard).
    top_regional_ref_region: str = "32"
    top_regional_ref_size: int = 40
    # Perimeter = industrial sites that emitted in the last N years (closed ones flagged).
    perimeter_window_years: int = 5

    @property
    def raw_dir(self) -> Path:
        return self.data_dir / "raw"

    @property
    def curated_dir(self) -> Path:
        return self.data_dir / "curated"

    @property
    def warehouse_path(self) -> Path:
        return self.data_dir / "warehouse.duckdb"

    @property
    def marts_path(self) -> Path:
        """DuckDB file written by dbt (dbt/profiles.yml)."""
        return self.data_dir / "marts.duckdb"

    @property
    def export_dir(self) -> Path:
        return self.data_dir / "export"

    @classmethod
    def from_env(cls) -> Settings:
        settings = cls()
        if data_dir := os.environ.get("DECARBO_DATA_DIR"):
            settings = replace(settings, data_dir=Path(data_dir))
        if _env_flag("DECARBO_OFFLINE"):
            settings = replace(settings, offline=True)
        return settings
