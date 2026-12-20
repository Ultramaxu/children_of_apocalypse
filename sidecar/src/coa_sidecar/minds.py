"""Minds: what the child thinks. A mind gets one event and returns commands."""
from __future__ import annotations

import json
import re
from dataclasses import dataclass, field
from typing import Any, Callable, Protocol

from .llm import LLM, LlmError, LlmRequest, ToolResult, ToolSpec, Turn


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


# --- The talking mind --------------------------------------------------------

NO_ARGS = {"type": "object", "properties": {}, "required": [], "additionalProperties": False}

TOOLS = (
    ToolSpec("say", "Say something out loud: one or two short sentences, the way you talk.",
             {"type": "object", "properties": {"text": {"type": "string", "description": "What you say."}},
              "required": ["text"], "additionalProperties": False}),
    ToolSpec("follow", "Follow the player.", NO_ARGS),
    ToolSpec("stay_here", "Stay where you are (you hide nearby and keep yourself busy).", NO_ARGS),
    ToolSpec("hide", "Take cover near where you are, and stay hidden.", NO_ARGS),
)

# Tool name -> game command (docs/protocol.md).
TOOL_COMMANDS: dict[str, Callable[[dict], Command]] = {
    "say": lambda args: Command("say", {"text": str(args.get("text", "")).strip()}),
    "follow": lambda args: Command("follow"),
    "stay_here": lambda args: Command("stay"),
    "hide": lambda args: Command("hide"),
}

RULES = """\
You are playing this child in a zombie survival game (Project Zomboid). The
player is the adult looking after you. Stay in character at all times.

How to act:
- Speak only through the say tool: one or two short sentences, in your own
  voice. Never narrate or describe actions in plain text.
- Use follow, stay_here and hide when the player asks you to, or when the
  situation clearly calls for it. You may refuse or argue, in character.
- Each player message comes with <game_state>: your situation right now
  (your orders, position, alert = how scared you are from 0 to 100, ...).
  Let it colour what you say, but don't recite it.
"""

REFUSAL_LINE = "I... don't want to talk about that."
DISTRACTED_LINE = "Huh? Sorry, I wasn't listening."  # the model could not be reached


# What a persona template's placeholders become when the game does not know.
PERSONA_DEFAULTS = {
    "town": "a small town",
    "player_first_name": "the adult",
    "player_name": "the adult",
}


def render_persona(template: str, context: dict) -> str:
    """Fill {placeholders} from the game's context (hello), else the defaults.

    Unknown placeholders are left as they are; <!-- comments --> (notes for
    whoever edits the persona) are dropped. Rendered once per game session,
    so the system prompt stays the same while playing (and keeps the cache).
    """
    template = re.sub(r"<!--.*?-->", "", template, flags=re.DOTALL)
    def fill(match: re.Match) -> str:
        key = match.group(1)
        value = context.get(key) or PERSONA_DEFAULTS.get(key)
        return str(value) if value else match.group(0)
    return re.sub(r"\{([a-z_]+)\}", fill, template)


def name_from_persona(persona: str) -> str | None:
    """The child's name, from the persona's "Your name is X." line."""
    match = re.search(r"Your name is ([A-Z][\w'-]*)", persona)
    return match.group(1) if match else None


class TalkingMind:
    """The child's mind on an LLM (through the LLM port).

    One request per thing the player says. The child answers by calling tools,
    which become game commands; the results ("done") go back at the start of
    the next user turn. The conversation is append-only (cache-friendly, and
    providers like Claude need their turns unchanged); after max_exchanges it
    starts fresh.
    """

    def __init__(self, llm: LLM, persona: str, log: Callable[[str], None] = print,
                 max_exchanges: int = 40, name: str | None = None):
        self.llm = llm
        self.persona_template = persona
        self.context: dict = {}
        self.system = self.build_system()
        self.name = name or name_from_persona(self.system)
        self.log = log
        self.max_exchanges = max_exchanges
        self.status: dict = {}
        self.cost_usd = 0.0
        self.fresh_conversation()

    def fresh_conversation(self) -> None:
        self.turns: list[Turn] = []
        self.pending: list[ToolResult] = []

    def handle(self, event: dict) -> list[Command]:
        kind, data = event.get("type"), event.get("data") or {}
        if kind == "heartbeat":
            self.status = data
        elif kind == "hello":
            self.status = data.get("child") or {}
            self.set_context(data.get("context") or {})
            if self.status.get("present"):
                return self.introduce()
        elif kind in ("child_died", "child_despawned", "child_spawned"):
            self.fresh_conversation()
            if kind == "child_spawned":
                return self.introduce()
        elif kind == "player_said":
            return self.reply(str(data.get("text", "")), data.get("state") or self.status)
        return []

    def build_system(self) -> str:
        return render_persona(self.persona_template, self.context).strip() + "\n\n" + RULES

    def set_context(self, context: dict) -> None:
        """A save's context (hello): another save means another conversation."""
        if context == self.context:
            return
        self.context = context
        system = self.build_system()
        if system != self.system:
            self.system = system
            self.fresh_conversation()

    def introduce(self) -> list[Command]:
        """Tell the game his name (it shows it, and names the NPC)."""
        return [Command("set_name", {"name": self.name})] if self.name else []

    def reply(self, text: str, state: dict) -> list[Command]:
        if len(self.turns) >= 2 * self.max_exchanges:
            self.fresh_conversation()
        framed = (f"<game_state>{json.dumps(state, sort_keys=True)}</game_state>\n"
                  f"<player>{text}</player>")
        user = Turn(role="user", text=framed, tool_results=tuple(self.pending))
        try:
            reply = self.llm.complete(LlmRequest(system=self.system, tools=TOOLS, turns=tuple(self.turns) + (user,)))
        except LlmError as e:
            self.log(f"llm failed: {e}")
            return [Command("say", {"text": DISTRACTED_LINE})]  # nothing of it is kept
        self.pending = []
        self.turns += [user, reply.assistant_turn]
        self.cost_usd += reply.usage.cost_usd
        u = reply.usage
        self.log(f"llm: in {u.input_tokens} (+{u.cache_read_tokens} cached, {u.cache_write_tokens} written) "
                 f"out {u.output_tokens}, ${u.cost_usd:.4f}, total ${self.cost_usd:.4f}")
        if reply.stop == "refused":
            return [Command("say", {"text": REFUSAL_LINE})]
        commands = []
        for call in reply.tool_calls:
            make = TOOL_COMMANDS.get(call.name)
            if make is None:
                self.pending.append(ToolResult(call.id, f"unknown tool {call.name}", is_error=True))
                continue
            commands.append(make(call.args))
            self.pending.append(ToolResult(call.id, "done"))
        if not any(c.action == "say" for c in commands) and reply.text.strip():
            commands.insert(0, Command("say", {"text": reply.text.strip()}))
        return commands
