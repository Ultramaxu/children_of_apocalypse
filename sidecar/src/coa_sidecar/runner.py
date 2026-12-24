"""The sidecar's loop: poll the game, let the mind think, send its commands.

An event that does not fit its schema (schemas/Event.v1.json), or that the mind
fails on, is skipped, and the game told (event_refused): it tells the player.
"""
from __future__ import annotations

import time
import traceback
from typing import Any, Callable

from .game import GameLink, GameUnavailable
from .minds import Command, Mind
from .schema import Schema

EVENT = Schema.load("Event", "coa/v1")
BACKOFF_S = [1, 2, 4, 8, 10]  # while the game is away: wait this long between tries


class Runner:
    def __init__(self, game: GameLink, mind: Mind,
                 sleep: Callable[[float], None] = time.sleep,
                 log: Callable[[str], None] = print):
        self.game, self.mind, self.sleep, self.log = game, mind, sleep, log
        self.failures = 0
        self.connected = False  # pragma: no mutate (None is as false)
        self.refused: set[tuple[str, str]] = set()  # what this game was told of already

    def step(self) -> None:
        """One poll (it waits for events), then the mind's answers."""
        try:
            events = self.game.poll()
        except GameUnavailable as e:
            if self.connected or self.failures == 0:
                self.log(f"game not reachable ({e}); retrying")
            self.connected = False  # pragma: no mutate (None is as false)
            self.sleep(BACKOFF_S[min(self.failures, len(BACKOFF_S) - 1)])
            self.failures += 1
            return
        if not self.connected:
            self.log(f"connected to the game (session {self.game.game_session})")
            self.connected, self.failures = True, 0
        if self.game.just_connected:
            self.refused.clear()
        if self.game.just_connected and not any(e.get("type") == "hello" for e in events):
            # The game says hello once per game; a sidecar started (or restarted)
            # later missed it, and the mind needs it (which save, its memories).
            try:
                self.game.send("hello")
                self.log("asked the game for its hello")
            except GameUnavailable as e:
                self.log(f"could not ask for hello: {e}")
        for event in events:
            self.log(f"event {event.get('id')} {event.get('type')} {event.get('data')}")
            self.take(event)
        self.send(self.mind.drain())

    def take(self, event: dict[str, Any]) -> None:
        problem = EVENT.problem(event)
        if problem is not None:
            self.refuse(event, "mismatch", problem)
            if event.get("type") == "hello":
                self.mind.leave_save()  # a new game, but of which save? Not to go on with the last one's memory
            return
        if event.get("type") == "look_at":
            event = self.with_picture(event)
        try:
            commands = self.mind.handle(event)
        except Exception as e:  # one event must not end his mind
            self.refuse(event, "error", f"{type(e).__name__}: {e}", traceback.format_exc())
            return
        self.send(commands)

    def with_picture(self, event: dict[str, Any]) -> dict[str, Any]:
        """What the player points at: the picture the game took of it, as data.picture (none if it has none)."""
        data = event["data"]
        try:
            picture = self.game.image(data["image"])
        except GameUnavailable as e:
            self.log(f"no picture for look_at {data['image']}: {e}")
            return event
        return {**event, "data": {**data, "picture": picture}}

    def refuse(self, event: dict[str, Any], reason: str, error: str, details: str = "") -> None:
        """Logged, and the game told, once per game for the same trouble."""
        kind = str(event.get("type"))
        if (kind, error) in self.refused:
            return
        self.refused.add((kind, error))
        self.log(f"could not take {kind} ({reason}): {error}")
        if details:
            self.log(details)
        self.send([Command("event_refused", {"event": kind, "reason": reason, "error": error})])

    def send(self, commands: list[Command]) -> None:
        for command in commands:
            try:
                sent = self.game.send(command.action, **command.args)
                self.log(f"command {sent['id']} {command.action} {command.args}")
            except GameUnavailable as e:
                self.log(f"could not send {command.action}: {e}")

    def run(self) -> None:  # pragma: no mutate block (the endless loop around step)
        while True:
            self.step()
