import argparse

import pytest

from ingest import cli


def test_parse_years():
    assert cli.parse_years("2015-2017") == (2015, 2016, 2017)
    assert cli.parse_years("2024, 2023,2024") == (2023, 2024)
    assert cli.parse_years("2008-2009,2025") == (2008, 2009, 2025)
    with pytest.raises(argparse.ArgumentTypeError):
        cli.parse_years(" , ")


def test_check_without_tables_exits_with_error(monkeypatch, tmp_path, capsys):
    monkeypatch.setenv("DECARBO_DATA_DIR", str(tmp_path / "empty"))
    with pytest.raises(SystemExit) as exc:
        cli.main(["check"])
    assert exc.value.code == 1
    assert "decarbo all" in capsys.readouterr().err
