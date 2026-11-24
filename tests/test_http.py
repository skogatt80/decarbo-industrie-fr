import os
import time
from dataclasses import replace

import httpx
import pytest

from ingest.http import Http, SourceUnavailable


def counting_transport(responses):
    """MockTransport returning `responses` in order; records the number of calls."""
    calls = []

    def handler(request: httpx.Request) -> httpx.Response:
        calls.append(request.url)
        return responses[min(len(calls), len(responses)) - 1]

    return httpx.MockTransport(handler), calls


def test_fetch_downloads_then_serves_fresh_cache(settings, tmp_path):
    transport, calls = counting_transport([httpx.Response(200, content=b"payload")])
    dest = tmp_path / "cache" / "file.bin"
    with Http(settings, transport) as http:
        assert http.fetch("https://example.org/f", dest).read_bytes() == b"payload"
        http.fetch("https://example.org/f", dest)
    assert len(calls) == 1
    assert not dest.with_name("file.bin.part").exists()


def test_fetch_retries_transient_errors(settings, tmp_path):
    transport, calls = counting_transport([httpx.Response(503), httpx.Response(200, content=b"ok")])
    with Http(settings, transport) as http:
        assert http.fetch("https://example.org/f", tmp_path / "f").read_bytes() == b"ok"
    assert len(calls) == 2


def test_fetch_uses_stale_cache_when_download_fails(settings, tmp_path):
    dest = tmp_path / "f"
    dest.write_bytes(b"old")
    old = time.time() - 365 * 86400
    os.utime(dest, (old, old))
    transport, _ = counting_transport([httpx.Response(500)])
    with Http(settings, transport) as http:
        assert http.fetch("https://example.org/f", dest).read_bytes() == b"old"


def test_fetch_without_cache_raises_source_unavailable(settings, tmp_path):
    transport, _ = counting_transport([httpx.Response(404)])
    with Http(settings, transport) as http, pytest.raises(SourceUnavailable):
        http.fetch("https://example.org/f", tmp_path / "f")


def test_offline_mode_never_hits_the_network(settings, tmp_path):
    transport, calls = counting_transport([httpx.Response(200, content=b"x")])
    offline = replace(settings, offline=True)
    with Http(offline, transport) as http:
        with pytest.raises(SourceUnavailable):
            http.fetch("https://example.org/f", tmp_path / "missing")
        cached = tmp_path / "cached"
        cached.write_bytes(b"c")
        assert http.fetch("https://example.org/f", cached).read_bytes() == b"c"
    assert calls == []


def test_get_json_caches_answers(settings, tmp_path):
    transport, calls = counting_transport([httpx.Response(200, json={"a": 1})])
    cache = tmp_path / "answer.json"
    with Http(settings, transport) as http:
        assert http.get_json("https://example.org/api", {"q": "x"}, cache_path=cache) == {"a": 1}
        assert http.get_json("https://example.org/api", {"q": "x"}, cache_path=cache) == {"a": 1}
    assert len(calls) == 1
    assert calls[0].params["q"] == "x"


def test_get_json_keep_reduces_the_answer_before_caching(settings, tmp_path):
    transport, _ = counting_transport([httpx.Response(200, json={"a": 1, "personal": "x"})])
    cache = tmp_path / "answer.json"
    with Http(settings, transport) as http:
        kept = http.get_json("https://example.org/api", cache_path=cache, keep=lambda d: d["a"])
    assert kept == 1 and cache.read_text(encoding="utf-8") == "1"


def test_retry_honours_retry_after(settings, tmp_path, monkeypatch):
    sleeps = []
    monkeypatch.setattr("ingest.http.time.sleep", sleeps.append)
    transport, calls = counting_transport(
        [httpx.Response(429, headers={"Retry-After": "7"}), httpx.Response(200, json={"a": 1})]
    )
    with Http(settings, transport) as http:
        assert http.get_json("https://example.org/api") == {"a": 1}
    assert len(calls) == 2 and sleeps == [7.0]


def test_requests_are_spaced_across_threads(settings, monkeypatch):
    sleeps = []
    monkeypatch.setattr("ingest.http.time.sleep", sleeps.append)
    monkeypatch.setattr("ingest.http.time.monotonic", lambda: 100.0)
    transport, _ = counting_transport([httpx.Response(200, json={})])
    with Http(replace(settings, pause_s=0.5), transport) as http:
        for _ in range(3):
            http.get_json("https://example.org/api")
    assert sleeps == [0.5, 1.0]  # 2nd and 3rd requests wait for their slot
