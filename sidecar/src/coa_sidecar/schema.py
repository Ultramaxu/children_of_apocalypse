"""JSON Schemas (schemas/<name>.v<N>.json): of what the sidecar saves
(records.py), and of the messages between the game and the mind
(docs/protocol.md). Mirrors the game's Schema.java.
"""
from __future__ import annotations

import json
from importlib import resources
from typing import Any

from jsonschema import Draft202012Validator
from jsonschema.exceptions import best_match


def load_schema(kind: str, version: str) -> dict:
    """The JSON Schema of a kind at a version (coa/vN), shipped with the sidecar."""
    name = f"{kind}.{version.removeprefix('coa/')}.json"
    return json.loads(resources.files(__package__).joinpath("schemas", name).read_text(encoding="utf-8"))


class Schema:
    def __init__(self, schema: dict) -> None:
        Draft202012Validator.check_schema(schema)
        self.validator = Draft202012Validator(schema)

    @staticmethod
    def load(kind: str, version: str) -> Schema:
        return Schema(load_schema(kind, version))

    def problem(self, data: Any) -> str | None:
        """Where the data does not fit, and why ("$.facts[0].hours: ..."), or None."""
        error = best_match(self.validator.iter_errors(data))
        return f"{error.json_path}: {error.message}" if error is not None else None
