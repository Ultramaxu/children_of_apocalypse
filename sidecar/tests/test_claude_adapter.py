"""ClaudeLLM: the LLM port on the Claude API (a fake client stands in for the SDK)."""
from types import SimpleNamespace as NS

import pytest

from coa_sidecar.adapters.claude import ClaudeLLM
from coa_sidecar.llm import Image, LlmError, LlmRequest, ToolResult, ToolSpec, Turn


class FakeClient:
    def __init__(self, response=None, error=None):
        self.calls = []
        self.response, self.error = response, error
        self.beta = NS(messages=NS(create=self.create))

    def create(self, **kwargs):
        self.calls.append(kwargs)
        if self.error:
            raise self.error
        return self.response


def response(content, stop="tool_use", **usage):
    u = dict(input_tokens=50, output_tokens=30, cache_read_input_tokens=1000, cache_creation_input_tokens=200)
    u.update(usage)
    return NS(content=content, stop_reason=stop, usage=NS(**u))


SAY = NS(type="tool_use", id="toolu_1", name="say", input={"text": "Whatever."})
THINK = NS(type="thinking", thinking="", signature="sig")
TOOLS = (ToolSpec("say", "Say it.", {"type": "object", "properties": {"text": {"type": "string"}},
                                     "required": ["text"], "additionalProperties": False}),)


def request(*turns):
    return LlmRequest(system="You are Theo.", tools=TOOLS, turns=turns or (Turn("user", "<player>hi</player>"),))


def test_the_request_sonnet_low_effort_fallbacks_and_two_cache_breakpoints():
    client = FakeClient(response([SAY]))
    ClaudeLLM(client).complete(request())
    call = client.calls[0]
    assert call["model"] == "claude-sonnet-5-5"
    assert call["output_config"] == {"effort": "low"}
    assert call["betas"] == ["server-side-fallback-2026-07-01"] and call["fallbacks"] == "default"
    assert call["system"] == [{"type": "text", "text": "You are Theo.", "cache_control": {"type": "ephemeral"}}]
    assert call["cache_control"] == {"type": "ephemeral"}, "automatic caching for the conversation"
    assert call["max_tokens"] >= 1024
    assert "thinking" not in call, "adaptive thinking is the default on Sonnet 5.5"


def test_tools_are_strict_with_their_schema():
    client = FakeClient(response([SAY]))
    ClaudeLLM(client).complete(request())
    assert client.calls[0]["tools"] == [{
        "name": "say", "description": "Say it.", "strict": True,
        "input_schema": {"type": "object", "properties": {"text": {"type": "string"}},
                         "required": ["text"], "additionalProperties": False},
    }]


def test_turns_tool_results_first_then_text_and_assistant_turns_unchanged():
    client = FakeClient(response([SAY]))
    raw = [THINK, SAY]
    ClaudeLLM(client).complete(request(
        Turn("user", "<player>hi</player>"),
        Turn("assistant", raw=raw),
        Turn("user", "<player>ok</player>", tool_results=(ToolResult("toolu_1", "done"),
                                                          ToolResult("toolu_2", "unknown tool", is_error=True))),
    ))
    messages = client.calls[0]["messages"]
    assert messages[0] == {"role": "user", "content": [{"type": "text", "text": "<player>hi</player>"}]}
    assert messages[1] == {"role": "assistant", "content": raw}, "thinking blocks go back as given"
    assert messages[2] == {"role": "user", "content": [
        {"type": "tool_result", "tool_use_id": "toolu_1", "content": "done"},
        {"type": "tool_result", "tool_use_id": "toolu_2", "content": "unknown tool", "is_error": True},
        {"type": "text", "text": "<player>ok</player>"},
    ]}


def test_the_reply_tool_calls_text_and_the_turn_to_keep():
    content = [THINK, NS(type="text", text="Hm."), SAY]
    reply = ClaudeLLM(FakeClient(response(content))).complete(request())
    assert [(c.id, c.name, c.args) for c in reply.tool_calls] == [("toolu_1", "say", {"text": "Whatever."})]
    assert reply.text == "Hm."
    assert reply.assistant_turn.role == "assistant" and reply.assistant_turn.raw is content
    assert reply.stop == "done"


def test_stop_reasons():
    assert ClaudeLLM(FakeClient(response([], stop="refusal"))).complete(request()).stop == "refused"
    assert ClaudeLLM(FakeClient(response([], stop="max_tokens"))).complete(request()).stop == "truncated"


def test_usage_and_cost_at_sonnet_5_5_prices():
    # $2 in, $10 out, $0.10 cache read, $2.50 cache write (5 min) per million tokens
    reply = ClaudeLLM(FakeClient(response([SAY]))).complete(request())
    u = reply.usage
    assert (u.input_tokens, u.cache_read_tokens, u.cache_write_tokens, u.output_tokens) == (50, 1000, 200, 30)
    expected = (50 * 2 + 1000 * 0.10 + 200 * 2.50 + 30 * 10) / 1_000_000
    assert abs(u.cost_usd - expected) < 1e-12


def test_api_failures_become_llm_errors():
    import anthropic
    failing = FakeClient(error=anthropic.APIConnectionError(request=None))
    with pytest.raises(LlmError):
        ClaudeLLM(failing).complete(request())


def test_a_request_without_tools_sends_none():
    client = FakeClient(response([NS(type="text", text="A memory.")], stop="end_turn"))
    ClaudeLLM(client).complete(LlmRequest(system="Fold.", tools=(), turns=(Turn("user", "Bob: hi"),)))
    assert "tools" not in client.calls[0]


def test_a_turn_s_images_go_after_its_tool_results_and_before_its_text():
    client = FakeClient(response([SAY]))
    look = Image(media_type="image/jpeg", data="AAAA")
    ClaudeLLM(client).complete(request(Turn("user", "<event>look</event>", tool_results=(ToolResult("toolu_1", "done"),),
                                            images=(look,))))
    assert client.calls[0]["messages"][0]["content"] == [
        {"type": "tool_result", "tool_use_id": "toolu_1", "content": "done"},
        {"type": "image", "source": {"type": "base64", "media_type": "image/jpeg", "data": "AAAA"}},
        {"type": "text", "text": "<event>look</event>"},
    ]
