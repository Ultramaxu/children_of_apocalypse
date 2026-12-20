"""The sidecar's side of the bridge to the game (docs/protocol.md)."""
from __future__ import annotations

import json
import urllib.error
import urllib.request
import uuid
from typing import Any, Protocol


class GameUnavailable(Exception):
    """The game is not running, or not answering, on its bridge port."""


class Http(Protocol):
    def get(self, url: str, timeout: float) -> dict[str, Any]: ...
    def post(self, url: str, body: dict[str, Any], timeout: float) -> dict[str, Any]: ...


class UrllibHttp:
    """JSON over HTTP with the standard library."""

    def get(self, url: str, timeout: float) -> dict[str, Any]:
        return self._call(urllib.request.Request(url), timeout)

    def post(self, url: str, body: dict[str, Any], timeout: float) -> dict[str, Any]:
        data = json.dumps(body).encode("utf-8")
        request = urllib.request.Request(url, data=data, method="POST",
                                         headers={"Content-Type": "application/json"})
        return self._call(request, timeout)

    @staticmethod
    def _call(request: urllib.request.Request, timeout: float) -> dict[str, Any]:
        try:
            with urllib.request.urlopen(request, timeout=timeout) as response:
                return json.loads(response.read().decode("utf-8"))
        except (urllib.error.URLError, ConnectionError, TimeoutError) as e:
            raise GameUnavailable(str(e)) from e


class GameLink:
    """Polls the game's events and sends it commands.

    Keeps a cursor (the last event id seen) and starts it over when the game
    reports a new session (a new game, or a restarted one). Commands are
    numbered within this sidecar's own session, so the game can tell a
    restarted sidecar from a repeated command.
    """

    def __init__(self, http: Http, base_url: str = "http://127.0.0.1:7124",
                 wait_s: int = 25, session: str | None = None):
        self.http = http
        self.base_url = base_url.rstrip("/")
        self.wait_s = wait_s
        self.session = session or uuid.uuid4().hex
        self.game_session: str | None = None
        self.after = 0
        self.next_id = 1

    def poll(self) -> list[dict[str, Any]]:
        """New events (waits up to wait_s for one)."""
        url = f"{self.base_url}/events?after={self.after}&wait={self.wait_s}"
        reply = self.http.get(url, timeout=self.wait_s + 5)
        session, events = reply.get("session"), reply.get("events", [])
        if session != self.game_session:
            started_over = self.after != 0
            self.game_session = session
            if started_over:
                self.after = 0  # a new game: its ids start over
                return []
        if events:
            self.after = max(self.after, max(e["id"] for e in events))
        return events

    def send(self, action: str, **args: Any) -> dict[str, Any]:
        command = {"session": self.session, "id": self.next_id, "action": action, "args": args}
        self.next_id += 1
        self.http.post(f"{self.base_url}/commands", command, timeout=5)
        return command
