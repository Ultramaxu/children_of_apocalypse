"""The sidecar's side of the bridge to the game (docs/protocol.md)."""
from __future__ import annotations

import json
import time
import urllib.error
import urllib.request
import uuid
from typing import Any, Callable, Protocol

from .llm import Image


class GameUnavailable(Exception):
    """The game is not running, or not answering, on its bridge port."""


class Http(Protocol):
    def get(self, url: str, timeout: float) -> dict[str, Any]: ...
    def post(self, url: str, body: dict[str, Any], timeout: float) -> dict[str, Any]: ...


class UrllibHttp:  # pragma: no mutate block
    """JSON over HTTP with the standard library. Tried against a stand-in game
    (test_http.py), not mutated: its timeouts and headers do not show there."""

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
        except (urllib.error.URLError, ConnectionError, TimeoutError, ValueError) as e:  # ValueError: not JSON
            raise GameUnavailable(str(e)) from e


def _numbered(event: Any) -> bool:
    """Can the cursor move past it? What else is in it is the runner's to check."""
    return (isinstance(event, dict) and isinstance(event.get("id"), (int, float))
            and isinstance(event.get("t", 0), (int, float)))


class GameLink:
    """Polls the game's events and sends it commands.

    Keeps a cursor (the last event id seen) and starts it over when the game
    reports a new session (a new game, or a restarted one). On first contact
    with a game session it skips history older than history_ms, so a
    restarted sidecar does not replay what the game said long ago (event t is
    wall-clock ms). Commands are numbered within this sidecar's own session,
    so the game can tell a restarted sidecar from a repeated command.
    """

    # pragma: no mutate start (the defaults are settings)
    def __init__(self, http: Http, base_url: str = "http://127.0.0.1:7124",
                 wait_s: int = 25, session: str | None = None, history_ms: int = 10_000,
                 clock_ms: Callable[[], float] = lambda: time.time() * 1000):
        # pragma: no mutate end
        self.http = http
        self.base_url = base_url.rstrip("/")
        self.wait_s = wait_s
        self.session = session or uuid.uuid4().hex
        self.game_session: str | None = None  # pragma: no mutate (any session differs from no session)
        self.after = 0
        self.next_id = 1
        self.history_ms = history_ms
        self.clock_ms = clock_ms
        self.first_contact = True  # pragma: no mutate (a new session sets it)
        self.just_connected = False  # this poll was the first contact with a game session  # pragma: no mutate (None is as false)

    def poll(self) -> list[dict[str, Any]]:
        """New events (waits up to wait_s for one)."""
        url = f"{self.base_url}/events?after={self.after}&wait={self.wait_s}"
        reply = self.http.get(url, timeout=self.wait_s + 5)
        self.just_connected = False  # pragma: no mutate (None is as false)
        events = reply.get("events", []) if isinstance(reply, dict) else None
        if not isinstance(events, list) or not all(_numbered(e) for e in events):
            raise GameUnavailable("not the game's answer")
        session = reply.get("session")
        if session != self.game_session:
            started_over = self.after != 0
            self.game_session = session
            self.first_contact = True
            if started_over:
                self.after = 0  # a new game: its ids start over
                return []
        if events:
            self.after = max(self.after, max(e["id"] for e in events))
        if self.first_contact:
            self.first_contact = False  # pragma: no mutate (None is as false)
            self.just_connected = True
            now = self.clock_ms()
            events = [e for e in events if now - e.get("t", 0) <= self.history_ms]
        return events

    def image(self, image_id: int, wait_s: int = 5) -> Image:
        """A picture the game keeps (look_at's): it may still be taking it, so wait a little."""
        reply = self.http.get(f"{self.base_url}/image?id={image_id}&wait={wait_s}", timeout=wait_s + 5)
        if not (isinstance(reply, dict) and isinstance(reply.get("media_type"), str)
                and isinstance(reply.get("data"), str)):
            problem = reply.get("error") if isinstance(reply, dict) else None
            raise GameUnavailable(str(problem or f"no image {image_id}"))
        return Image(media_type=reply["media_type"], data=reply["data"])

    def send(self, action: str, **args: Any) -> dict[str, Any]:
        command = {"session": self.session, "id": self.next_id, "action": action, "args": args}
        self.next_id += 1
        self.http.post(f"{self.base_url}/commands", command, timeout=5)
        return command
