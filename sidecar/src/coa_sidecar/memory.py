"""What the child remembers of a save, and where it's kept.

One Memory per save (the game's save_id), saved as a ChildMemory record
(docs/records.md):

- facts: what he chose to remember (the remember tool).
- episodes: earlier conversations, each folded into a few sentences in his
  own words when its chunk closed.
- transcript: the open chunk, as plain lines, saved after every exchange so
  a sidecar restart loses nothing (it gets folded at the next start).
- recent: the last lines of the chunk folded last, word for word, so the
  next chunk picks up where the talk left off (the episode is a summary).
- died_at: when he died, if he did (a save from before brings him back).

Everything is stamped with the game's world hours, so reloading an older save
forgets what happened after it: that future never happened for this child.
"""
from __future__ import annotations

import json
import os
import re
import time
from dataclasses import asdict, dataclass, field
from pathlib import Path
from typing import Callable, Protocol

from .records import Records

KIND = "ChildMemory"


@dataclass
class Fact:
    text: str
    hours: float
    when: str  # as the game shows it: "day 2, 13:00"


@dataclass
class Episode:
    text: str
    from_hours: float
    to_hours: float
    when: str


@dataclass
class Line:
    who: str
    text: str
    hours: float
    when: str


@dataclass
class Memory:
    facts: list[Fact] = field(default_factory=list)
    episodes: list[Episode] = field(default_factory=list)
    transcript: list[Line] = field(default_factory=list)
    recent: list[Line] = field(default_factory=list)
    died_at: float | None = None

    def forget_after(self, hours: float) -> int:
        """An older save was loaded: drop what is stamped after it. Returns how much."""
        before = self._count()
        self.facts = [f for f in self.facts if f.hours <= hours]
        self.episodes = [e for e in self.episodes if e.to_hours <= hours]
        self.transcript = [line for line in self.transcript if line.hours <= hours]
        self.recent = [line for line in self.recent if line.hours <= hours]
        if self.died_at is not None and self.died_at > hours:
            self.died_at = None
        return before - self._count()

    def _count(self) -> int:
        return len(self.facts) + len(self.episodes) + len(self.transcript) + len(self.recent)

    def block(self, max_episodes: int = 12, max_facts: int = 60) -> str:
        """The memories for the system prompt: the latest episodes, facts, then the last lines."""
        if not self.episodes and not self.facts and not self.recent:
            return ""
        lines = ["<memories>",
                 "Your memories from before this conversation. They are yours: let them shape",
                 "what you say and do; don't recite them."]
        if self.episodes:
            lines.append("What happened (oldest first):")
            lines += [f"- {e.when}: {e.text}" for e in self.episodes[-max_episodes:]]
        if self.facts:
            lines.append("Things you chose to remember:")
            lines += [f"- {f.when}: {f.text}" for f in self.facts[-max_facts:]]
        if self.recent:
            lines.append("Just before, word for word:")
            lines += [f"{line.who}: {line.text}" for line in self.recent]
        lines.append("</memories>")
        return "\n".join(lines)

    def to_spec(self) -> dict:
        return asdict(self)

    @staticmethod
    def from_spec(spec: dict) -> Memory:
        return Memory(
            facts=[Fact(**f) for f in spec.get("facts", [])],
            episodes=[Episode(**e) for e in spec.get("episodes", [])],
            transcript=[Line(**line) for line in spec.get("transcript", [])],
            recent=[Line(**line) for line in spec.get("recent", [])],  # since coa/v1 (added, optional)
            died_at=spec.get("died_at"),
        )


class MemoryStore(Protocol):
    def load(self, save_id: str) -> Memory | None:
        """The save's memory, None if there is none yet. Raises RecordError if unreadable."""
        ...

    def save(self, save_id: str, memory: Memory) -> None: ...

    def archive(self, save_id: str) -> None:
        """Keep the save's memory aside (he died; a new child starts afresh)."""
        ...


class InMemoryStore:
    """Memories for as long as the sidecar runs (tests, or no persistence)."""

    def __init__(self) -> None:
        self.memories: dict[str, dict] = {}

    def load(self, save_id: str) -> Memory | None:
        spec = self.memories.get(save_id)
        return Memory.from_spec(json.loads(json.dumps(spec))) if spec is not None else None

    def save(self, save_id: str, memory: Memory) -> None:
        self.memories[save_id] = json.loads(json.dumps(memory.to_spec()))

    def archive(self, save_id: str) -> None:
        self.memories.pop(save_id, None)


def default_data_dir() -> Path:
    """$XDG_DATA_HOME/coa-sidecar, outside the repo and the game (mod updates never touch it)."""
    base = os.environ.get("XDG_DATA_HOME") or Path.home() / ".local" / "share"
    return Path(base) / "coa-sidecar"


_records = Records()
_records.register(KIND, current="coa/v1", migrations={})


class FileMemoryStore:
    """<root>/saves/<save_id>/memory.json, a ChildMemory record."""

    def __init__(self, root: Path, clock_ms: Callable[[], int] = lambda: int(time.time() * 1000)):
        self.root, self.clock_ms = Path(root), clock_ms

    def _dir(self, save_id: str) -> Path:
        if not re.fullmatch(r"[\w-]{1,64}", save_id):
            raise ValueError(f"memory: not a save id: {save_id!r}")
        return self.root / "saves" / save_id

    def load(self, save_id: str) -> Memory | None:
        path = self._dir(save_id) / "memory.json"
        if not path.exists():
            return None
        spec = _records.read(KIND, json.loads(path.read_text(encoding="utf-8")))
        return Memory.from_spec(spec) if spec is not None else None

    def save(self, save_id: str, memory: Memory) -> None:
        folder = self._dir(save_id)
        folder.mkdir(parents=True, exist_ok=True)
        record = _records.wrap(KIND, memory.to_spec(), saved_at=self.clock_ms())
        tmp = folder / "memory.json.tmp"
        tmp.write_text(json.dumps(record, indent=1, ensure_ascii=False), encoding="utf-8")
        tmp.replace(folder / "memory.json")  # atomic: a crash never leaves half a file

    def archive(self, save_id: str) -> None:
        path = self._dir(save_id) / "memory.json"
        if path.exists():
            path.replace(path.with_name(f"memory-{self.clock_ms()}.json"))
