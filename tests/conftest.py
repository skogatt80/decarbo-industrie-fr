from __future__ import annotations

import pytest

from ingest.config import Settings


@pytest.fixture(autouse=True)
def no_sleep(monkeypatch: pytest.MonkeyPatch) -> None:
    """Retries and rate limiting must not slow the test suite down."""
    monkeypatch.setattr("ingest.http.time.sleep", lambda _s: None)


@pytest.fixture
def settings(tmp_path) -> Settings:
    return Settings(data_dir=tmp_path / "data", pause_s=0, max_tries=2, api_workers=2)
