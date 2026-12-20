"""Versioned records (docs/records.md), the sidecar's side: coa_sidecar.records."""
import pytest

from coa_sidecar.records import RecordError, Records


def registry():
    r = Records()
    r.register("Mood", current="coa/v2", migrations={
        "coa/v0": ("coa/v1", lambda s: {"fear": s["scared"]}),
        "coa/v1": ("coa/v2", lambda s: {"alert": s["fear"] * 100}),
    })
    return r


def test_wraps_a_spec_at_the_current_version():
    assert registry().wrap("Mood", {"alert": 12}, saved_at=1234) == {
        "apiVersion": "coa/v2", "kind": "Mood", "metadata": {"savedAt": 1234}, "spec": {"alert": 12}}


def test_reads_a_current_record_as_it_is():
    r = registry()
    assert r.read("Mood", r.wrap("Mood", {"alert": 12}, saved_at=0)) == {"alert": 12}


def test_migrates_an_older_record_step_by_step():
    assert registry().read("Mood", {"apiVersion": "coa/v1", "kind": "Mood", "spec": {"fear": 0.5}}) == {"alert": 50}


def test_data_from_before_records_is_coa_v0():
    assert registry().read("Mood", {"scared": 0.25}) == {"alert": 25}


def test_a_record_newer_than_the_code_is_refused():
    with pytest.raises(RecordError, match="newer"):
        registry().read("Mood", {"apiVersion": "coa/v9", "kind": "Mood", "spec": {}})


def test_another_kind_is_refused():
    with pytest.raises(RecordError):
        registry().read("Mood", {"apiVersion": "coa/v2", "kind": "Orders", "spec": {}})


def test_a_missing_step_is_reported():
    r = Records()
    r.register("Gap", current="coa/v2", migrations={})
    with pytest.raises(RecordError, match="coa/v1"):
        r.read("Gap", {"apiVersion": "coa/v1", "kind": "Gap", "spec": {}})


def test_a_failing_migration_is_a_record_error():
    r = Records()
    r.register("Bad", current="coa/v1", migrations={"coa/v0": ("coa/v1", lambda s: 1 / 0)})
    with pytest.raises(RecordError, match="Bad"):
        r.read("Bad", {"x": 1})


def test_nothing_saved_reads_as_none():
    assert registry().read("Mood", None) is None
