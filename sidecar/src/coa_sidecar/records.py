"""Versioned records with migrations (docs/records.md), the sidecar's side.

Everything the sidecar saves is an envelope {apiVersion, kind, metadata, spec};
older records are migrated step by step on read; data from before records is
coa/v0; a record newer than the code is refused (and must not be overwritten).
So is one that does not fit its kind's JSON Schema (schemas/<kind>.v<N>.json):
damaged, or edited by hand.
Mirrors the game's COA/lib/Records.lua.
"""
from __future__ import annotations

import json
import re
from importlib import resources
from typing import Any, Callable

from jsonschema import Draft202012Validator
from jsonschema.exceptions import best_match

LEGACY = "coa/v0"
Migration = tuple[str, Callable[[dict], dict]]  # (to version, migrate(spec) -> spec)


class RecordError(Exception):
    """A record that can't be read: newer than the code, wrong kind, broken."""


def load_schema(kind: str, version: str) -> dict:
    """The JSON Schema of a kind's spec at a version, shipped with the sidecar."""
    name = f"{kind}.{version.removeprefix('coa/')}.json"
    return json.loads(resources.files(__package__).joinpath("schemas", name).read_text(encoding="utf-8"))


def _number(version: Any) -> int | None:
    match = re.fullmatch(r"coa/v(\d+)", str(version))
    return int(match.group(1)) if match else None


class Records:
    def __init__(self) -> None:
        self.kinds: dict[str, tuple[str, dict[str, Migration]]] = {}
        self.validators: dict[str, Draft202012Validator] = {}

    def register(self, kind: str, current: str, migrations: dict[str, Migration],
                 schema: dict | None = None) -> None:
        """schema: of the spec at the current version; without one, any spec is taken."""
        if _number(current) is None:
            raise ValueError(f"records: bad current version for {kind}: {current}")
        self.kinds[kind] = (current, migrations)
        if schema is not None:
            Draft202012Validator.check_schema(schema)
            self.validators[kind] = Draft202012Validator(schema)

    def wrap(self, kind: str, spec: dict, saved_at: float) -> dict:
        current, _ = self._kind(kind)
        return {"apiVersion": current, "kind": kind, "metadata": {"savedAt": saved_at}, "spec": spec}

    def read(self, kind: str, saved: Any) -> dict | None:
        """The spec at the current version (migrated), or None if nothing was saved."""
        if saved is None:
            return None
        current, migrations = self._kind(kind)
        if not isinstance(saved, dict):
            raise RecordError(f"records: {kind} is not an object")
        if "apiVersion" not in saved:
            version, spec = LEGACY, saved  # from before records: the whole thing is the spec
        else:
            if saved.get("kind") != kind:
                raise RecordError(f"records: expected {kind}, found {saved.get('kind')}")
            version, spec = saved["apiVersion"], saved.get("spec")
        n = _number(version)
        if n is None:
            raise RecordError(f"records: bad version {version} for {kind}")
        if n > _number(current):
            raise RecordError(f"records: {kind} {version} is newer than this sidecar ({current})")
        while version != current:
            if version not in migrations:
                raise RecordError(f"records: no migration for {kind} from {version}")
            to, migrate = migrations[version]
            try:
                spec = migrate(spec)
            except Exception as e:  # a migration is code too: report, don't crash
                raise RecordError(f"records: migrating {kind} from {version}: {e}") from e
            version = to
        self._check(kind, spec)
        return spec

    def _check(self, kind: str, spec: Any) -> None:
        if kind not in self.validators:
            return
        error = best_match(self.validators[kind].iter_errors(spec))
        if error is not None:
            raise RecordError(f"records: {kind} does not fit its schema at {error.json_path}: {error.message}")

    def _kind(self, kind: str) -> tuple[str, dict[str, Migration]]:
        if kind not in self.kinds:
            raise RecordError(f"records: unknown kind {kind}")
        return self.kinds[kind]
