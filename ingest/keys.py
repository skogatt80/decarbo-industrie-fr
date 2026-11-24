"""Identifier normalisation: SIRET, SIREN, AIOT (installation classée).

The AIOT code is the site key of the whole project: it is the IREP `identifiant`,
the Géorisques `codeAIOT` and, for French installations, the EU ETS
`PERMIT_IDENTIFIER` without its two leading zeros (verified 2026-10, cf. docs/sources.md).
"""

from __future__ import annotations

import re

_NON_DIGITS = re.compile(r"\D")
_PERMIT_AS_AIOT = re.compile(r"[0-9]{8,10}")


def normalize_siret(value: object) -> str | None:
    """14-digit SIRET as text, or None. No zero-padding: public sources keep leading zeros."""
    if value is None:
        return None
    digits = _NON_DIGITS.sub("", str(value))
    return digits if len(digits) == 14 else None


def siren_of(siret: str | None) -> str | None:
    return siret[:9] if siret else None


def normalize_aiot(value: object) -> str | None:
    """10-digit AIOT code (zero-padded), or None if the value is not a plain number."""
    if value is None:
        return None
    text = str(value).strip()
    if not text or not text.isascii() or not text.isdigit() or len(text) > 10:
        return None
    return text.zfill(10)


def aiot_from_permit(permit: object) -> str | None:
    """AIOT code derived from a French EU ETS permit identifier.

    Only purely numeric permits of 8 to 10 digits qualify; other patterns
    (e.g. aviation permits such as `12345-01/01/2012-V1`) return None.
    """
    if permit is None:
        return None
    if isinstance(permit, int):
        permit = str(permit).zfill(8)
    text = str(permit).strip()
    if not _PERMIT_AS_AIOT.fullmatch(text):
        return None
    return text.zfill(10)
