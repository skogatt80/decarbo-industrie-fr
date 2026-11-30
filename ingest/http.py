"""Network access with a local cache and a degraded mode.

Strategy (never crash the whole pipeline because one source is down):
  - offline mode: serve the cached copy, or raise `SourceUnavailable`;
  - fresh cached copy: serve it without downloading;
  - otherwise download (timeout + retries on transient errors); on failure serve a
    stale cached copy if any (with a warning), else raise `SourceUnavailable`.
"""

from __future__ import annotations

import json
import logging
import math
import threading
import time
from collections.abc import Callable
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path
from typing import Any, TypeVar

import httpx

from .config import Settings

log = logging.getLogger(__name__)

TRANSIENT_STATUS = {429, 500, 502, 503, 504}
NEVER_EXPIRES = math.inf
# Per-key API lookups stop when the first ones all fail (API down) instead of retrying every key.
FAIL_FAST_AFTER = 20
# Longest wait honoured from a `Retry-After` header.
MAX_RETRY_AFTER_S = 60.0

T = TypeVar("T")


class SourceUnavailable(RuntimeError):
    """A source can be reached neither online nor from the local cache."""


def retry_after_s(response: httpx.Response) -> float:
    """Seconds asked by a `Retry-After` header (numeric form only), capped; 0 if absent."""
    try:
        return min(float(response.headers.get("retry-after", 0)), MAX_RETRY_AFTER_S)
    except ValueError:
        return 0.0


def is_fresh(path: Path, max_age_days: float) -> bool:
    if not path.exists() or path.stat().st_size == 0:
        return False
    age_days = (time.time() - path.stat().st_mtime) / 86400
    return age_days <= max_age_days


class Http:
    """Thin wrapper around a shared `httpx.Client` (thread-safe) bound to settings."""

    def __init__(self, settings: Settings, transport: httpx.BaseTransport | None = None):
        self.settings = settings
        self._transport = transport
        self._client: httpx.Client | None = None
        self._lock = threading.Lock()
        self._next_request_at = 0.0

    def __enter__(self) -> Http:
        return self

    def __exit__(self, *exc: object) -> None:
        self.close()

    def close(self) -> None:
        if self._client is not None:
            self._client.close()
            self._client = None

    @property
    def client(self) -> httpx.Client:
        with self._lock:
            if self._client is None:
                self._client = httpx.Client(
                    follow_redirects=True,
                    timeout=self.settings.timeout_s,
                    headers={"User-Agent": self.settings.user_agent},
                    transport=self._transport,
                )
            return self._client

    def _throttle(self) -> None:
        """Start requests at least `pause_s` apart, all threads together."""
        if self.settings.pause_s <= 0:
            return
        with self._lock:
            now = time.monotonic()
            start = max(now, self._next_request_at)
            self._next_request_at = start + self.settings.pause_s
        if start > now:
            time.sleep(start - now)

    def _max_age(self, max_age_days: float | None) -> float:
        return self.settings.cache_days if max_age_days is None else max_age_days

    def _with_retries(self, action: Callable[[], T]) -> T:
        last_error: Exception | None = None
        for attempt in range(1, self.settings.max_tries + 1):
            wait = 2.0 ** (attempt - 1)
            try:
                self._throttle()
                return action()
            except httpx.HTTPStatusError as exc:
                if exc.response.status_code not in TRANSIENT_STATUS:
                    raise
                last_error = exc
                wait = max(wait, retry_after_s(exc.response))
            except httpx.TransportError as exc:
                last_error = exc
            if attempt < self.settings.max_tries:
                time.sleep(wait)
        assert last_error is not None
        raise last_error

    def fetch(
        self, url: str, dest: Path, max_age_days: float | None = None, force: bool = False
    ) -> Path:
        """Download `url` to `dest` (cache) and return the local path."""
        if self.settings.offline:
            if dest.exists() and dest.stat().st_size > 0:
                return dest
            raise SourceUnavailable(f"offline mode and no cached copy of {url}")
        if not force and is_fresh(dest, self._max_age(max_age_days)):
            return dest

        dest.parent.mkdir(parents=True, exist_ok=True)
        tmp = dest.with_name(dest.name + ".part")

        def download() -> None:
            with self.client.stream("GET", url) as resp:
                resp.raise_for_status()
                with tmp.open("wb") as fh:
                    for chunk in resp.iter_bytes():
                        fh.write(chunk)

        try:
            self._with_retries(download)
            if tmp.stat().st_size == 0:
                raise SourceUnavailable(f"empty response from {url}")
            tmp.replace(dest)
            return dest
        except (httpx.HTTPError, SourceUnavailable, OSError) as exc:
            tmp.unlink(missing_ok=True)
            if dest.exists() and dest.stat().st_size > 0:
                log.warning("download failed (%s): using stale cache %s", exc, dest.name)
                return dest
            raise SourceUnavailable(f"{url}: {exc}") from exc

    def get_json(
        self,
        url: str,
        params: dict[str, Any] | None = None,
        cache_path: Path | None = None,
        max_age_days: float | None = None,
        headers: dict[str, str] | None = None,
        keep: Callable[[Any], Any] | None = None,
    ) -> Any:
        """GET a JSON document, optionally cached on disk.

        `keep` reduces the answer before it is cached and returned (e.g. to drop personal data).
        """
        cached = cache_path is not None and cache_path.exists()
        if cached and (self.settings.offline or is_fresh(cache_path, self._max_age(max_age_days))):
            return json.loads(cache_path.read_text(encoding="utf-8"))
        if self.settings.offline:
            raise SourceUnavailable(f"offline mode and no cached copy of {url}")

        def call() -> Any:
            resp = self.client.get(url, params=params, headers=headers)
            resp.raise_for_status()
            return resp.json() if keep is None else keep(resp.json())

        try:
            data = self._with_retries(call)
        except (httpx.HTTPError, ValueError) as exc:
            if cache_path is not None and cache_path.exists():
                log.warning("request failed (%s): using stale cache %s", exc, cache_path.name)
                return json.loads(cache_path.read_text(encoding="utf-8"))
            raise SourceUnavailable(f"{url}: {exc}") from exc
        if cache_path is not None:
            cache_path.parent.mkdir(parents=True, exist_ok=True)
            cache_path.write_text(json.dumps(data, ensure_ascii=False), encoding="utf-8")
        return data

    def get_text(self, url: str, cache_path: Path, max_age_days: float | None = None) -> str:
        """GET a text document (e.g. an HTML page to scrape links from), cached on disk."""
        return self.fetch(url, cache_path, max_age_days=max_age_days).read_text(encoding="utf-8")


def lookup_each[R](
    keys: list[str], fetch_one: Callable[[str], R | None], workers: int, label: str
) -> tuple[list[R], int]:
    """Run `fetch_one` (cached per key by the caller) over `keys` with a thread pool.

    Returns (results that are not None, number of unavailable keys). Raises
    `SourceUnavailable` when every key failed, or as soon as the first FAIL_FAST_AFTER did.
    """
    found: list[R] = []
    unavailable = 0
    give_up = threading.Event()
    failed = object()
    # Counted by the workers themselves: when the main thread did it while reading
    # pool.map in order, fast-failing workers could run through every key first.
    lock = threading.Lock()
    done = failures = 0

    def task(key: str) -> object:
        nonlocal done, failures
        if give_up.is_set():
            return failed
        try:
            result = fetch_one(key)
        except SourceUnavailable:
            result = failed
        with lock:
            done += 1
            if result is failed:
                failures += 1
                if failures == done == FAIL_FAST_AFTER:
                    give_up.set()
        return result

    with ThreadPoolExecutor(max_workers=workers) as pool:
        for i, result in enumerate(pool.map(task, keys), 1):
            if result is failed:
                unavailable += 1
            elif result is not None:
                found.append(result)
            if i % 250 == 0:
                log.info("%s: %s/%s looked up", label, i, len(keys))
    if give_up.is_set():
        raise SourceUnavailable(f"{label} API unreachable: first {FAIL_FAST_AFTER} lookups failed")
    if keys and unavailable == len(keys):
        raise SourceUnavailable(f"{label} API unreachable and no cached answer")
    return found, unavailable
