"""The sidecar's loop: poll the game, let the mind think, send its commands."""
from __future__ import annotations

import time
from typing import Callable

from .game import GameLink, GameUnavailable
from .minds import Command, Mind

BACKOFF_S = [1, 2, 4, 8, 10]  # while the game is away: wait this long between tries


class Runner:
    def __init__(self, game: GameLink, mind: Mind,
                 sleep: Callable[[float], None] = time.sleep,
                 log: Callable[[str], None] = print):
        self.game, self.mind, self.sleep, self.log = game, mind, sleep, log
        self.failures = 0
        self.connected = False  # pragma: no mutate (None is as false)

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
            self.send(self.mind.handle(event))
        self.send(self.mind.drain())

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
