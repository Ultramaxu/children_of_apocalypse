"""ClaudeLLM: the LLM port on the Claude API (the only file importing anthropic).

- Claude Sonnet 5.5, adaptive thinking (its default), low effort: short chat
  turns where speed matters.
- Prompt caching: an explicit breakpoint at the end of the system prompt
  (persona and rules, which never change), plus automatic caching for the
  growing conversation. The game state goes in each user turn, never in the
  system prompt, so it does not invalidate the cache.
- Server-side refusal fallbacks ("default": routed by refusal category).
- Tools are strict, in a fixed order (a changing tool list would break the cache).
- Assistant turns go back exactly as received (thinking blocks included).
"""
from __future__ import annotations

from typing import Any

import anthropic

from ..llm import LlmError, LlmReply, LlmRequest, ToolCall, ToolSpec, Turn, Usage

MODEL = "claude-sonnet-5-5"
MAX_TOKENS = 2048  # deliberately short replies (one or two sentences and a tool call or two)

# $ per million tokens (cache writes: the 5-minute TTL, 1.25x input).
PRICES = {
    "claude-sonnet-5-5": {"input": 2.00, "output": 10.00, "cache_read": 0.10, "cache_write": 2.50},
}


class ClaudeLLM:
    def __init__(self, client: Any = None, model: str = MODEL, effort: str = "low"):
        self.client = client if client is not None else anthropic.Anthropic()  # pragma: no mutate (tests always give one)
        self.model = model
        self.effort = effort

    def complete(self, request: LlmRequest) -> LlmReply:
        params: dict[str, Any] = dict(
            model=self.model,
            max_tokens=MAX_TOKENS,
            betas=["server-side-fallback-2026-07-01"],
            fallbacks="default",
            output_config={"effort": self.effort},
            cache_control={"type": "ephemeral"},
            system=[{"type": "text", "text": request.system, "cache_control": {"type": "ephemeral"}}],
            messages=[_message(t) for t in request.turns],
        )
        if request.tools:  # folding memories needs none
            params["tools"] = [_tool(t) for t in request.tools]
        try:
            response = self.client.beta.messages.create(**params)
        except anthropic.APIError as e:  # connection, timeout and every API status error
            raise LlmError(f"{type(e).__name__}: {e}") from e
        return _reply(response, self.model)


def _tool(spec: ToolSpec) -> dict[str, Any]:
    return {"name": spec.name, "description": spec.description, "strict": True, "input_schema": spec.parameters}


def _message(turn: Turn) -> dict[str, Any]:
    if turn.role == "assistant":
        return {"role": "assistant", "content": turn.raw}
    content: list[dict[str, Any]] = []
    for r in turn.tool_results:
        block = {"type": "tool_result", "tool_use_id": r.call_id, "content": r.content}
        if r.is_error:
            block["is_error"] = True
        content.append(block)
    for image in turn.images:  # after the tool results, which must come first; before the text about them
        content.append({"type": "image", "source": {"type": "base64", "media_type": image.media_type, "data": image.data}})
    if turn.text:
        content.append({"type": "text", "text": turn.text})
    return {"role": "user", "content": content}


def _reply(response: Any, model: str) -> LlmReply:
    texts, calls = [], []
    for block in response.content:
        if block.type == "text":
            texts.append(block.text)
        elif block.type == "tool_use":
            calls.append(ToolCall(block.id, block.name, dict(block.input)))
    stop = {"refusal": "refused", "max_tokens": "truncated"}.get(response.stop_reason, "done")
    return LlmReply(text="".join(texts), tool_calls=tuple(calls),
                    assistant_turn=Turn(role="assistant", raw=response.content),
                    usage=_usage(response.usage, model), stop=stop)


def _usage(u: Any, model: str) -> Usage:
    n = lambda name: int(getattr(u, name, 0) or 0)  # fields may be absent or None  # pragma: no mutate (None or 0 is 0)
    usage = {"input": n("input_tokens"), "cache_read": n("cache_read_input_tokens"),
             "cache_write": n("cache_creation_input_tokens"), "output": n("output_tokens")}
    price = PRICES.get(model, PRICES[MODEL])
    cost = sum(usage[k] * price[k] for k in usage) / 1_000_000
    return Usage(input_tokens=usage["input"], cache_read_tokens=usage["cache_read"],
                 cache_write_tokens=usage["cache_write"], output_tokens=usage["output"], cost_usd=cost)
