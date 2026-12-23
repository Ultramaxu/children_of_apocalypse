"""The real HTTP client (UrllibHttp) against a stand-in game on a local port."""
import json
import threading
import time
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer

import pytest

from coa_sidecar.game import GameLink, GameUnavailable, UrllibHttp


class StandInGame(BaseHTTPRequestHandler):
    commands = []

    def do_GET(self):
        now_ms = int(time.time() * 1000)
        body = {"session": "g1", "events": [{"id": 1, "t": now_ms, "type": "ping", "data": {}}]}
        self._reply(200, body)

    def do_POST(self):
        length = int(self.headers["Content-Length"])
        StandInGame.commands.append(json.loads(self.rfile.read(length)))
        self._reply(202, {"queued": 1})

    def _reply(self, status, body):
        self._send(status, json.dumps(body).encode())

    def _send(self, status, data):
        self.send_response(status)
        self.send_header("Content-Type", "application/json")
        self.send_header("Content-Length", str(len(data)))
        self.end_headers()
        self.wfile.write(data)

    def log_message(self, *args):
        pass


@pytest.fixture
def game_url():
    server = ThreadingHTTPServer(("127.0.0.1", 0), StandInGame)
    thread = threading.Thread(target=server.serve_forever, daemon=True)
    thread.start()
    yield f"http://127.0.0.1:{server.server_address[1]}"
    server.shutdown()


def test_polls_and_sends_over_real_http(game_url):
    game = GameLink(UrllibHttp(), base_url=game_url, wait_s=1, session="side1")
    assert [e["type"] for e in game.poll()] == ["ping"]
    game.send("say", text="pong")
    assert StandInGame.commands[-1] == {"session": "side1", "id": 1, "action": "say", "args": {"text": "pong"}}


def test_another_program_on_the_port_is_no_game(game_url, monkeypatch):
    monkeypatch.setattr(StandInGame, "do_GET", lambda self: self._send(200, b"<html>"))
    with pytest.raises(GameUnavailable):
        GameLink(UrllibHttp(), base_url=game_url, wait_s=1).poll()


def test_no_game_on_the_port_is_game_unavailable():
    game = GameLink(UrllibHttp(), base_url="http://127.0.0.1:9", wait_s=1)
    with pytest.raises(GameUnavailable):
        game.poll()
