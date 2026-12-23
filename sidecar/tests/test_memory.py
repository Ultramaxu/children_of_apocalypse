"""Memory (coa_sidecar.memory): what the child remembers of a save, and where it's kept."""
import json
import re
from dataclasses import fields

import pytest

from coa_sidecar.memory import Episode, Fact, FileMemoryStore, Line, Memory
from coa_sidecar.records import RecordError
from coa_sidecar.schema import load_schema


def a_memory():
    return Memory(
        facts=[Fact("Bob's sister is Anna.", hours=10, when="day 1, 17:00"),
               Fact("Bob promised to find my mom.", hours=30, when="day 2, 13:00")],
        episodes=[Episode("We met in the laundromat. I was scared.", from_hours=5, to_hours=8, when="day 1, 12:00"),
                  Episode("We hid in a barn all night.", from_hours=25, to_hours=28, when="day 2, 08:00")],
        transcript=[Line("Bob", "Are you ok?", hours=31, when="day 2, 14:00"),
                    Line("Theo", "Yeah.", hours=31, when="day 2, 14:00")],
    )


# --- older saves --------------------------------------------------------------

def test_reloading_an_older_save_forgets_what_happened_after_it():
    m = a_memory()
    dropped = m.forget_after(20)
    assert [f.text for f in m.facts] == ["Bob's sister is Anna."]
    assert [e.text for e in m.episodes] == ["We met in the laundromat. I was scared."]
    assert m.transcript == []
    assert dropped == 4


def test_an_episode_that_straddles_the_save_is_forgotten_too():
    m = Memory(episodes=[Episode("long day", from_hours=5, to_hours=15, when="day 1")])
    m.forget_after(10)
    assert m.episodes == []


def test_a_death_after_the_save_never_happened():
    m = Memory(died_at=40)
    m.forget_after(30)
    assert m.died_at is None


def test_the_same_or_a_later_time_forgets_nothing():
    m = a_memory()
    assert m.forget_after(31) == 0
    assert len(m.facts) == 2 and len(m.transcript) == 2


# --- the memories block (in the system prompt) -----------------------------------

def test_the_block_lists_episodes_then_facts_with_when():
    block = a_memory().block()
    assert block.startswith("<memories>") and block.endswith("</memories>")
    assert "- day 1, 12:00: We met in the laundromat. I was scared." in block
    assert "- day 2, 13:00: Bob promised to find my mom." in block
    assert block.index("laundromat") < block.index("barn") < block.index("Anna")


def test_the_block_keeps_only_the_latest():
    m = Memory(episodes=[Episode(f"e{i}", i, i, f"day {i}") for i in range(20)],
               facts=[Fact(f"f{i}", i, f"day {i}") for i in range(100)])
    block = m.block(max_episodes=3, max_facts=2)
    assert "e16" not in block and "e17" in block and "e19" in block
    assert "f97" not in block and "f98" in block and "f99" in block


def test_nothing_remembered_no_block():
    assert Memory().block() == ""


def test_the_transcript_is_not_in_the_block():
    assert "Are you ok?" not in a_memory().block()


# --- the file store ---------------------------------------------------------------

def test_a_save_without_memory_yet(tmp_path):
    assert FileMemoryStore(tmp_path).load("1797-000001") is None


def test_saves_a_child_memory_record_and_reads_it_back(tmp_path):
    store = FileMemoryStore(tmp_path, clock_ms=lambda: 4242)
    store.save("1797-000001", a_memory())
    saved = json.loads((tmp_path / "saves" / "1797-000001" / "memory.json").read_text())
    assert (saved["apiVersion"], saved["kind"], saved["metadata"]) == ("coa/v1", "ChildMemory", {"savedAt": 4242})
    assert store.load("1797-000001") == a_memory()


def test_a_memory_from_a_newer_sidecar_is_refused(tmp_path):
    path = tmp_path / "saves" / "s1" / "memory.json"
    path.parent.mkdir(parents=True)
    path.write_text(json.dumps({"apiVersion": "coa/v9", "kind": "ChildMemory", "spec": {}}))
    with pytest.raises(RecordError):
        FileMemoryStore(tmp_path).load("s1")


FACT = {"text": "The mall is dangerous", "hours": 5.0, "when": "day 1"}
EPISODE = {"text": "We found a home", "from_hours": 1.0, "to_hours": 2.0, "when": "day 1"}


@pytest.mark.parametrize("spec, where", [
    (None, "$"),
    ([], "$"),
    ({"dreams": ["a dog"]}, "$"),  # a newer sidecar's: refused, or writing it back would drop it
    ({"facts": None}, "$.facts"),
    ({"facts": ["The mall"]}, "$.facts[0]"),
    ({"facts": [FACT, {**FACT, "mood": "sad"}]}, "$.facts[1]"),
    ({"facts": [{"text": "The mall"}]}, "$.facts[0]"),
    ({"facts": [{**FACT, "hours": "late"}]}, "$.facts[0].hours"),
    ({"facts": [{**FACT, "text": 5}]}, "$.facts[0].text"),
    ({"episodes": [{**EPISODE, "to_hours": None}]}, "$.episodes[0].to_hours"),
    ({"transcript": [FACT]}, "$.transcript[0]"),
    ({"recent": [FACT]}, "$.recent[0]"),
    ({"folded": [FACT]}, "$.folded[0]"),
    ({"long_ago": "a while"}, "$.long_ago"),
    ({"died_at": "noon"}, "$.died_at"),
    ({"child_sex": "robot"}, "$.child_sex"),
])
def test_a_damaged_memory_is_refused_and_says_where(tmp_path, spec, where):
    path = tmp_path / "saves" / "s1" / "memory.json"
    path.parent.mkdir(parents=True)
    path.write_text(json.dumps({"apiVersion": "coa/v1", "kind": "ChildMemory", "metadata": {}, "spec": spec}))
    with pytest.raises(RecordError, match=re.escape(f"ChildMemory does not fit its schema at {where}: ")):
        FileMemoryStore(tmp_path).load("s1")


@pytest.mark.parametrize("cls, part", [(Memory, None), (Fact, "fact"), (Episode, "episode"), (Line, "line")])
def test_the_schema_has_every_field_we_save(cls, part):
    """A field added to one and not the other would make every new memory unreadable."""
    schema = load_schema("ChildMemory", "coa/v1")
    assert set((schema["$defs"][part] if part else schema)["properties"]) == {f.name for f in fields(cls)}


def test_a_full_memory_fits_its_schema(tmp_path):
    memory = a_memory()
    memory.recent, memory.folded = memory.transcript[:1], memory.episodes[:1]
    memory.long_ago, memory.died_at, memory.child_sex = memory.episodes[0], 40.5, "girl"
    store = FileMemoryStore(tmp_path)
    store.save("s1", memory)
    assert store.load("s1") == memory


def test_a_memory_from_before_the_later_fields_is_read(tmp_path):
    path = tmp_path / "saves" / "s1" / "memory.json"
    path.parent.mkdir(parents=True)
    old = {"facts": [{**FACT, "hours": 5}], "episodes": [EPISODE], "transcript": [], "died_at": None}
    path.write_text(json.dumps({"apiVersion": "coa/v1", "kind": "ChildMemory", "metadata": {}, "spec": old}))
    memory = FileMemoryStore(tmp_path).load("s1")
    assert (memory.facts[0].hours, memory.episodes[0].text) == (5, "We found a home")
    assert (memory.recent, memory.folded, memory.long_ago, memory.died_at, memory.child_sex) == ([], [], None, None, "boy")


def test_archiving_keeps_the_old_memory_beside_and_frees_the_slot(tmp_path):
    store = FileMemoryStore(tmp_path, clock_ms=lambda: 4242)
    store.save("s1", a_memory())
    store.archive("s1")
    assert store.load("s1") is None
    assert (tmp_path / "saves" / "s1" / "memory-4242.json").exists()


def test_save_ids_cannot_escape_the_folder(tmp_path):
    with pytest.raises(ValueError):
        FileMemoryStore(tmp_path).load("../../etc")


# --- the last lines, word for word, across chunks ------------------------------------

def test_the_last_lines_of_a_closed_chunk_carry_over_word_for_word():
    m = Memory(recent=[Line("Rebecca", "On va vers les maisons au nord.", 5, "day 1, 09:25"),
                       Line("Theo", "Okay. Je reste avec toi.", 5, "day 1, 09:25")])
    block = m.block()
    assert "Just before, word for word:" in block
    assert "Rebecca: On va vers les maisons au nord." in block
    assert block.index("Just before") > block.index("<memories>")


def test_the_recent_lines_alone_make_a_block():
    assert Memory(recent=[Line("Bob", "Hi", 1, "day 1")]).block() != ""


def test_an_older_save_forgets_recent_lines_after_it_too():
    m = Memory(recent=[Line("Bob", "early", 1, "day 1"), Line("Bob", "later", 9, "day 1")])
    m.forget_after(5)
    assert [line.text for line in m.recent] == ["early"]


def test_older_records_without_recent_lines_still_read(tmp_path):
    spec = a_memory().to_spec()
    del spec["recent"]
    assert Memory.from_spec(spec).recent == []


# --- long ago: old episodes folded into one summary ---------------------------------

def test_long_ago_comes_first_in_the_block():
    m = Memory(long_ago=Episode("Long ago I lost my mom.", 1, 40, "day 1, 08:00"),
               episodes=[Episode("We hid in a barn.", 50, 52, "day 3, 10:00")])
    block = m.block()
    assert "Long ago (day 1, 08:00 on): Long ago I lost my mom." in block
    assert block.index("lost my mom") < block.index("barn")


def test_long_ago_alone_makes_a_block():
    assert Memory(long_ago=Episode("x", 1, 2, "day 1")).block() != ""


def test_an_older_save_than_long_ago_rebuilds_it_from_the_folded_episodes():
    folded = [Episode("early", 1, 5, "day 1"), Episode("middle", 10, 15, "day 1"), Episode("late", 20, 30, "day 2")]
    m = Memory(long_ago=Episode("everything", 1, 30, "day 1"), folded=folded,
               episodes=[Episode("after", 40, 45, "day 2")])
    m.forget_after(18)
    assert m.long_ago is None, "it knew of things after the save"
    assert [e.text for e in m.episodes] == ["early", "middle"], "back from the folded ones, up to the save"
    assert m.folded == []


def test_a_long_ago_before_the_save_is_kept():
    m = Memory(long_ago=Episode("everything", 1, 30, "day 1"), folded=[Episode("early", 1, 30, "day 1")])
    m.forget_after(35)
    assert m.long_ago is not None and len(m.folded) == 1


def test_long_ago_and_folded_read_from_older_records_as_empty():
    spec = Memory().to_spec()
    del spec["long_ago"], spec["folded"]
    m = Memory.from_spec(spec)
    assert m.long_ago is None and m.folded == []


def test_long_ago_round_trips(tmp_path):
    from coa_sidecar.memory import FileMemoryStore
    store = FileMemoryStore(tmp_path)
    m = Memory(long_ago=Episode("x", 1, 2, "day 1"), folded=[Episode("y", 1, 2, "day 1")])
    store.save("s1", m)
    assert store.load("s1") == m
