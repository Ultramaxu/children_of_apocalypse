"""The LLM port: what a mind needs from a language model, provider-neutral.

Adapters (coa_sidecar/adapters/) implement it for a provider: Claude first,
local models later. Nothing outside the adapters imports a provider SDK.
"""
from __future__ import annotations

from dataclasses import dataclass, field
from typing import Any, Literal, Protocol


@dataclass(frozen=True)
class ToolSpec:
    """A tool the model may call: a JSON Schema for its arguments."""
    name: str
    description: str
    parameters: dict[str, Any]


@dataclass(frozen=True)
class ToolCall:
    id: str
    name: str
    args: dict[str, Any]


@dataclass(frozen=True)
class ToolResult:
    call_id: str
    content: str
    is_error: bool = False


@dataclass(frozen=True)
class Image:
    """A picture in a user turn: base64 data of that media type (image/jpeg, ...)."""
    media_type: str
    data: str


@dataclass(frozen=True)
class Turn:
    """One turn of the conversation.

    A user turn has text and/or the results of the previous turn's tool calls,
    and may show pictures (images).
    An assistant turn is whatever the adapter returned in LlmReply.assistant_turn:
    `raw` is the provider's own form of it, handed back unchanged in later
    requests (Claude needs its turns, thinking included, exactly as given).
    """
    role: Literal["user", "assistant"]
    text: str = ""
    tool_results: tuple[ToolResult, ...] = ()
    raw: Any = None
    images: tuple[Image, ...] = ()


@dataclass(frozen=True)
class LlmRequest:
    system: str             # the stable part: persona and rules (cache-friendly)
    tools: tuple[ToolSpec, ...]
    turns: tuple[Turn, ...]  # append-only: earlier turns are never edited


@dataclass(frozen=True)
class Usage:
    input_tokens: int = 0
    cache_read_tokens: int = 0
    cache_write_tokens: int = 0
    output_tokens: int = 0
    cost_usd: float = 0.0


@dataclass(frozen=True)
class LlmReply:
    text: str
    tool_calls: tuple[ToolCall, ...]
    assistant_turn: Turn
    usage: Usage = field(default_factory=Usage)
    stop: Literal["done", "refused", "truncated"] = "done"


class LlmError(Exception):
    """The model could not be reached or answered with an error."""


class LLM(Protocol):
    def complete(self, request: LlmRequest) -> LlmReply:
        """One request. Raises LlmError when the model can't answer."""
        ...
