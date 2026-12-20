"""Minds: what the child thinks. A mind gets one event and returns commands."""
from __future__ import annotations

from dataclasses import dataclass, field
from typing import Any, Protocol


@dataclass(frozen=True)
class Command:
    action: str
    args: dict[str, Any] = field(default_factory=dict)


class Mind(Protocol):
    def handle(self, event: dict[str, Any]) -> list[Command]: ...


class EchoMind:
    """For testing the bridge without an LLM: answers pings and greets."""

    def handle(self, event: dict[str, Any]) -> list[Command]:
        kind, data = event.get("type"), event.get("data") or {}
        if kind == "ping":
            return [Command("say", {"text": "pong"})]
        if kind == "child_spawned":
            return [Command("say", {"text": "Hi! I'm here."})]
        if kind == "hello" and (data.get("child") or {}).get("present"):
            return [Command("say", {"text": "I'm back."})]
        return []
