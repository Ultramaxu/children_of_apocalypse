"""Minds: an event in, commands out."""
from coa_sidecar.minds import Command, EchoMind
from fakes import event


def test_echo_answers_a_ping_with_pong():
    assert EchoMind().handle(event(1, "ping")) == [Command("say", {"text": "pong"})]


def test_echo_greets_a_new_child():
    assert EchoMind().handle(event(1, "child_spawned")) == [Command("say", {"text": "Hi! I'm here."})]


def test_echo_says_hello_when_the_game_starts_with_a_child():
    with_child = event(1, "hello", {"child": {"present": True}})
    without = event(1, "hello", {"child": {"present": False}})
    assert EchoMind().handle(with_child) == [Command("say", {"text": "I'm back."})]
    assert EchoMind().handle(without) == []


def test_echo_ignores_the_rest():
    for type_ in ("heartbeat", "orders_changed", "command_done", "child_died"):
        assert EchoMind().handle(event(1, type_)) == []
