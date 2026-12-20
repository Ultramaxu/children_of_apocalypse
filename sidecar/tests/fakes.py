"""Fakes for the sidecar's ports: the game's HTTP, a clock, a log."""
from coa_sidecar.game import GameUnavailable


class FakeHttp:
    """Answers GET /events from a script, records POSTs; can be 'down'."""

    def __init__(self, responses=None):
        self.responses = list(responses or [])
        self.gets = []
        self.posts = []
        self.down = False

    def get(self, url, timeout):
        self.gets.append(url)
        if self.down:
            raise GameUnavailable("connection refused")
        if self.responses:
            return self.responses.pop(0)
        return {"session": "g1", "events": []}

    def post(self, url, body, timeout):
        if self.down:
            raise GameUnavailable("connection refused")
        self.posts.append((url, body))
        return {"queued": 1}


def event(id, type, data=None):
    return {"id": id, "t": 0, "type": type, "data": data or {}}
