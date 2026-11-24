import polars as pl
import pytest

from ingest.geo import (
    DEPARTMENT_TO_REGION,
    department_of_insee,
    haversine_km,
    normalize_department,
    to_wgs84_many,
)
from ingest.keys import aiot_from_permit, normalize_aiot, normalize_siret, siren_of


@pytest.mark.parametrize(
    ("value", "expected"),
    [
        ("562 094 425 00468", "56209442500468"),
        ("56209442500468", "56209442500468"),
        ("562094425", None),  # a SIREN is not a SIRET
        (None, None),
        ("", None),
    ],
)
def test_normalize_siret(value, expected):
    assert normalize_siret(value) == expected


def test_siren_of():
    assert siren_of("56209442500468") == "562094425"
    assert siren_of(None) is None


@pytest.mark.parametrize(
    ("permit", "expected"),
    [
        ("07000956", "0007000956"),
        ("0007000956", "0007000956"),
        ("123456789", "0123456789"),
        (7000956, "0007000956"),  # cell typed as a number lost its leading zero
        ("12345-01/01/2012-V1", None),  # aviation-style permit
        ("06301117A", None),
        ("UK-E-AV-12345", None),
        ("1234567", None),
        (None, None),
    ],
)
def test_aiot_from_permit(permit, expected):
    assert aiot_from_permit(permit) == expected


@pytest.mark.parametrize(
    ("value", "expected"),
    [("0007000956", "0007000956"), ("7000956", "0007000956"), ("12345678901", None),
     ("0007.00956", None), ("", None), (None, None)],
)  # fmt: skip
def test_normalize_aiot(value, expected):
    assert normalize_aiot(value) == expected


def test_department_and_region_codes():
    assert len(DEPARTMENT_TO_REGION) == 101
    assert DEPARTMENT_TO_REGION["59"] == "32"
    assert DEPARTMENT_TO_REGION["2A"] == "94"
    assert department_of_insee("59183") == "59"
    assert department_of_insee("97411") == "974"
    assert department_of_insee("2A004") == "2A"
    assert department_of_insee("123") is None
    assert normalize_department("01 ") == "01"
    assert normalize_department("1") == "01"
    assert normalize_department("99") is None


def test_to_wgs84_many_handles_several_crs():
    lons, lats = to_wgs84_many(
        [2.29, 600000.0, 650454.98, None, 0.0, 1.0],
        [51.01, 2428000.0, 7105095.04, 1.0, 0.0, 1.0],
        [4326, 27572, 2154, 4326, 4326, 999999],
    )
    assert (lons[0], lats[0]) == (2.29, 51.01)
    assert 2.2 < lons[1] < 2.5 and 48.7 < lats[1] < 49.0  # Lambert II étendu: Paris
    assert 2.2 < lons[2] < 2.4 and 50.9 < lats[2] < 51.1  # Lambert-93: Dunkerque area
    assert lons[3] is None  # missing coordinate
    assert lons[4] is None  # (0, 0) is a placeholder, not a location
    assert lons[5] is None  # unknown EPSG


def test_haversine_km():
    frame = pl.DataFrame({"a": [2.3522], "b": [48.8566], "c": [3.0573], "d": [50.6292]})
    km = frame.select(haversine_km(pl.col("a"), pl.col("b"), pl.col("c"), pl.col("d")))
    assert km.item() == pytest.approx(204, abs=2)  # Paris - Lille
