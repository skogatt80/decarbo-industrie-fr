"""Command line: `decarbo all` (fetch + build) and `decarbo check` (coherence report)."""

from __future__ import annotations

import argparse
import logging
import sys
from dataclasses import replace

from . import checks, pipeline
from .build import warehouse
from .config import Settings

# Internal reference counts (prive/, gitignored), compared locally when present.
PRIVATE_REFERENCE = "references_hdf.json"


def parse_years(text: str) -> tuple[int, ...]:
    """'2015-2025' or '2023,2024' -> tuple of years."""
    years: set[int] = set()
    for part in text.split(","):
        part = part.strip()
        if "-" in part:
            start, end = (int(p) for p in part.split("-", 1))
            years.update(range(start, end + 1))
        elif part:
            years.add(int(part))
    if not years:
        raise argparse.ArgumentTypeError(f"no year in {text!r}")
    return tuple(sorted(years))


def _print_report(settings: Settings, region: str) -> None:
    tables = warehouse.read(settings)
    if "sites" not in tables:
        print("No curated tables: run `decarbo all` first.", file=sys.stderr)
        raise SystemExit(1)
    lines = checks.report(tables, region=region)
    private = settings.private_dir / PRIVATE_REFERENCE
    if private.exists():
        lines.append((f"Local comparison with {private.name} (do not publish)", ""))
        lines.extend(checks.private_comparison(tables, private))
    width = max(len(label) for label, _ in lines)
    for label, value in lines:
        print(f"{label:<{width}}  {value}")


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(prog="decarbo", description=__doc__)
    sub = parser.add_subparsers(dest="command", required=True)
    run = sub.add_parser("all", help="fetch public sources and build curated tables")
    run.add_argument("--offline", action="store_true", help="use the local cache only")
    run.add_argument("--irep-years", type=parse_years, help="e.g. 2015-2025 or 2023,2024")
    for source in pipeline.SOURCES:
        run.add_argument(f"--skip-{source.replace('_', '-')}", action="store_true")
    check = sub.add_parser("check", help="print coherence checks on curated tables")
    for p in (run, check):
        p.add_argument("--region", default="32", help="INSEE region code for the regional focus")
    args = parser.parse_args(argv)

    logging.basicConfig(
        level=logging.INFO, format="%(asctime)s %(levelname)s %(name)s: %(message)s"
    )
    settings = Settings.from_env()
    if args.command == "all":
        if args.offline:
            settings = replace(settings, offline=True)
        if args.irep_years:
            settings = replace(settings, irep_years=args.irep_years)
        skip = frozenset(s for s in pipeline.SOURCES if getattr(args, f"skip_{s}"))
        pipeline.run(settings, skip=skip)
    _print_report(settings, args.region)
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
