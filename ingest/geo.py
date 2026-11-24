"""Geographic helpers: reprojection to WGS84, department and region codes."""

from __future__ import annotations

from collections import defaultdict
from collections.abc import Sequence
from functools import lru_cache

import polars as pl
from pyproj import Transformer
from pyproj.exceptions import CRSError, ProjError

# Region code (COG, since 2016) of each department code.
_REGION_DEPARTMENTS = {
    "84": "01 03 07 15 26 38 42 43 63 69 73 74",
    "27": "21 25 39 58 70 71 89 90",
    "53": "22 29 35 56",
    "24": "18 28 36 37 41 45",
    "94": "2A 2B",
    "44": "08 10 51 52 54 55 57 67 68 88",
    "32": "02 59 60 62 80",
    "11": "75 77 78 91 92 93 94 95",
    "28": "14 27 50 61 76",
    "75": "16 17 19 23 24 33 40 47 64 79 86 87",
    "76": "09 11 12 30 31 32 34 46 48 65 66 81 82",
    "52": "44 49 53 72 85",
    "93": "04 05 06 13 83 84",
    "01": "971",
    "02": "972",
    "03": "973",
    "04": "974",
    "06": "976",
}
DEPARTMENT_TO_REGION = {
    dep: region for region, deps in _REGION_DEPARTMENTS.items() for dep in deps.split()
}


def department_of_insee(insee: str | None) -> str | None:
    """Department code of a commune INSEE code ('59183' -> '59', '97411' -> '974')."""
    if not insee:
        return None
    insee = insee.strip().upper()
    if len(insee) != 5:
        return None
    return insee[:3] if insee.startswith("97") else insee[:2]


def normalize_department(code: str | None) -> str | None:
    """Clean a department code ('01 ' -> '01', '1' -> '01')."""
    if code is None:
        return None
    code = code.strip().upper()
    if code.isdigit() and len(code) == 1:
        code = code.zfill(2)
    return code if code in DEPARTMENT_TO_REGION else None


@lru_cache(maxsize=32)
def _transformer(epsg: int) -> Transformer:
    return Transformer.from_crs(epsg, 4326, always_xy=True)


def _valid(lon: float, lat: float) -> bool:
    return -180 <= lon <= 180 and -90 <= lat <= 90 and not (lon == 0 and lat == 0)


def to_wgs84_many(
    xs: Sequence[float | None], ys: Sequence[float | None], epsgs: Sequence[int | None]
) -> tuple[list[float | None], list[float | None]]:
    """Reproject point coordinates to (lon, lat), grouping calls by source EPSG."""
    n = len(xs)
    lons: list[float | None] = [None] * n
    lats: list[float | None] = [None] * n
    groups: dict[int, list[int]] = defaultdict(list)
    for i in range(n):
        if xs[i] is not None and ys[i] is not None and epsgs[i] is not None:
            groups[epsgs[i]].append(i)
    for epsg, idx in groups.items():
        if epsg == 4326:
            out_x = [xs[i] for i in idx]
            out_y = [ys[i] for i in idx]
        else:
            try:
                out_x, out_y = _transformer(epsg).transform(
                    [xs[i] for i in idx], [ys[i] for i in idx]
                )
            except (CRSError, ProjError):
                continue
        for i, lon, lat in zip(idx, out_x, out_y, strict=True):
            if lon is not None and lat is not None and _valid(float(lon), float(lat)):
                lons[i] = float(lon)
                lats[i] = float(lat)
    return lons, lats


def haversine_km(lon1: pl.Expr, lat1: pl.Expr, lon2: pl.Expr, lat2: pl.Expr) -> pl.Expr:
    """Great-circle distance (km) between two points, as a polars expression."""
    dlat = (lat2 - lat1).radians()
    dlon = (lon2 - lon1).radians()
    a = (dlat / 2).sin() ** 2 + lat1.radians().cos() * lat2.radians().cos() * (dlon / 2).sin() ** 2
    return 2 * 6371.0 * a.sqrt().clip(upper_bound=1.0).arcsin()
