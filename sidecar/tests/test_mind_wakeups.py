"""TalkingMind: events that wake him, and the budget that keeps them in check."""
from coa_sidecar.budget import Budget, InMemoryBudgetStore, Limits
from coa_sidecar.minds import IF_YOU_LIKE, MUSE, MUSING_WORDS, SICK_WORDS, SLEPT_WORDS, TIRED_LINE, TONES, WAKEUPS, Command, TalkingMind
from coa_sidecar.schema import load_schema
from fakes import event
from test_talking_mind import FakeLLM, said, talks

LIMITS = Limits(events_per_game_hour=2, remarks_per_game_hour=1, calls_per_day=5)


def mind(llm, limits=LIMITS):
    budget = Budget(limits, store=InMemoryBudgetStore(), today=lambda: "2026-12-20", log=lambda line: None)
    m = TalkingMind(llm, persona="Your name is Theo.", log=lambda line: None, budget=budget)
    m.handle(event(1, "hello", {"context": {"player_first_name": "Bob", "world_hours": 10.0}}))
    return m


def wake(type, data=None, hours=10.0):
    return event(5, type, dict(data or {}, state={"world_hours": hours, "alert": 30}))


SAYS = ([("say", {"text": "Whoa."})], "", "done")


def test_many_zombies_wake_him():
    llm = FakeLLM(SAYS)
    assert mind(llm).handle(wake("zombies_many", {"count": 14})) == [Command("say", {"text": "Whoa."})]
    turn = talks(llm)[0].turns[-1].text
    assert "<event>" in turn and "14" in turn
    assert '"alert": 30' in turn, "with the state that came with it"


def test_each_wakeup_tells_the_model_what_happened():
    cases = {"player_hurt": ({}, "Bob"), "child_hurt": ({"by": "zombie"}, "zombie"),
             "sickness_hurts": ({}, "You are sick, and it is wearing you out: you feel weaker than before."),
             "player_back": ({"hours": 5}, "5"), "entered_avoid_area": ({"name": "the mall"}, "the mall")}
    for type, (data, needle) in cases.items():
        llm = FakeLLM(SAYS)
        mind(llm, Limits(events_per_game_hour=9, calls_per_day=9)).handle(wake(type, data))
        text = talks(llm)[0].turns[-1].text
        assert "<event>" in text and needle in text, type


def test_over_the_hours_budget_he_says_a_line_of_his_own_without_a_call():
    llm = FakeLLM(SAYS, SAYS)
    m = mind(llm)
    m.handle(wake("player_hurt", hours=10.0))
    m.handle(wake("child_hurt", hours=10.2))
    assert m.handle(wake("zombies_many", {"count": 12}, hours=10.5)) == [
        Command("say_line", {"key": "zombiesMany", "vars": {}})]
    assert len(talks(llm)) == 2
    assert m.handle(wake("entered_avoid_area", {"name": "the mall"}, hours=10.6)) == [
        Command("say_line", {"key": "avoidArea", "vars": {"place": "the mall"}})]


def test_over_the_days_budget_he_is_too_tired_to_talk():
    llm = FakeLLM(*[SAYS] * 10)
    m = mind(llm, Limits(events_per_game_hour=9, calls_per_day=2))
    m.handle(said("Hi"))
    m.handle(said("Hi"))
    assert m.handle(said("Hi")) == [Command("say", {"text": TIRED_LINE})]
    assert len(talks(llm)) == 2


def test_the_budget_counts_every_call():
    llm = FakeLLM(SAYS, SAYS)
    m = mind(llm)
    m.handle(said("Hi"))
    m.handle(wake("player_hurt"))
    assert m.budget.status(10.0)["calls_today"] == 2
    assert m.budget.status(10.0)["events_this_hour"] == 1


def test_folding_memories_is_upkeep_even_over_the_budget():
    llm = FakeLLM(SAYS, ([], "We talked.", "done"))
    m = mind(llm, Limits(events_per_game_hour=1, calls_per_day=1))
    m.handle(said("Hi"))
    m.handle(event(9, "child_died"))
    assert len(llm.requests) == 2, "the fold went through"
    assert m.memory.episodes[0].text == "We talked."


def test_after_spending_it_tells_the_game_where_the_budget_stands():
    llm = FakeLLM(SAYS)
    m = mind(llm)
    assert m.drain() == []
    m.handle(said("Hi"))
    [status] = m.drain()
    assert status.action == "mind_status"
    assert status.args["calls_today"] == 1 and status.args["calls_per_day"] == LIMITS.calls_per_day
    assert abs(status.args["cost_session_usd"] - 0.001) < 1e-9
    assert m.drain() == [], "once per change"


def test_safe_again_after_zombies_wakes_him_and_he_may_stay_quiet():
    llm = FakeLLM(([], "", "done"))
    assert mind(llm).handle(wake("encounter_over", {"seconds": 12, "zombies": 3})) == []
    text = talks(llm)[0].turns[-1].text
    assert "<event>" in text and "12" in text and "3" in text


def safe_again(**clearing):
    """What the model is told once he is safe again."""
    llm = FakeLLM(SAYS)
    mind(llm).handle(wake("encounter_over", {"seconds": 12, "zombies": 5, **clearing}))
    return talks(llm)[0].turns[-1].text.split("<event>")[1].split("</event>")[0]


def test_safe_again_he_knows_the_player_killed_them_and_did_not_run_off():
    assert "killed" not in safe_again()
    few = safe_again(kills=1)
    assert "killed 1 of them" in few and "not running off" in few and "time" not in few
    assert "first time" in safe_again(kills=4, times=1, habit="first")
    assert "again" in safe_again(kills=4, times=2, habit="again")
    used = safe_again(kills=4, times=7, habit="used_to_it")
    assert "7 times" in used and "used to it" in used
    assert "safe again" in used and "killed 4 of them" in used, "all of it"


def test_safe_again_over_the_budget_his_line_goes_by_how_used_to_it_he_is():
    m = mind(FakeLLM(), Limits(events_per_game_hour=0))
    assert m.handle(wake("encounter_over", {"seconds": 5, "zombies": 1, "kills": 3, "times": 2, "habit": "again"})) == [
        Command("say_line", {"key": "fightOver_again", "vars": {}})]


def test_safe_again_over_the_budget_maybe_a_line_of_his_own():
    llm = FakeLLM(SAYS, SAYS)
    m = mind(llm)
    m.handle(wake("player_hurt", hours=10.0))
    m.handle(wake("child_hurt", hours=10.1))
    assert m.handle(wake("encounter_over", {"seconds": 5, "zombies": 1}, hours=10.2)) == [
        Command("say_line", {"key": "fightOver", "vars": {}})]


def told(data):
    """What the model is told of a belongings event."""
    llm = FakeLLM(SAYS)
    mind(llm).handle(wake("belongings", data))
    return talks(llm)[0].turns[-1].text.split("<event>")[1].split("</event>")[0]


def test_given_food_wakes_the_child_and_says_what():
    llm = FakeLLM(([("say", {"text": "Crackers! Thanks."})], "", "done"))
    assert mind(llm).handle(wake("belongings", {"given": ["Crackers"]})) == [
        Command("say", {"text": "Crackers! Thanks."})]
    text = talks(llm)[0].turns[-1].text
    assert "<event>Bob has just given you: Crackers." in text


def test_given_a_coat_and_dressed_in_it():
    assert told({"given": ["Coat", "Nails x20"], "put_on": ["Coat"], "took_off": ["Old Coat"]}) == (
        "Bob has just given you: Coat, Nails x20. Bob has just put on you: Coat. "
        "Bob has just taken off you (you still have it): Old Coat.")


def test_things_taken():
    assert told({"taken": ["Knife"]}) == "Bob has just taken from you: Knife."


def test_belongings_over_the_budget_nothing_is_said():
    llm = FakeLLM(SAYS, SAYS)
    m = mind(llm)
    m.handle(wake("player_armed", {"weapon": "Axe"}, hours=10.0))
    assert m.handle(wake("belongings", {"given": ["Hat"], "put_on": ["Hat"]}, hours=10.2)) == []
    assert len(talks(llm)) == 1


def noticed(kind, data):
    """What the model is told of something he noticed."""
    llm = FakeLLM(SAYS)
    m = mind(llm)
    m.handle(wake(kind, data))
    return talks(llm)[0].turns[-1].text.split("<event>")[1].split("</event>")[0], m


def test_the_player_armed_is_told_with_the_tone_of_his_alert():
    text, m = noticed("player_armed", {"weapon": "Axe", "kind": "melee", "tone": "uneasy"})
    assert text == ("You see that Bob has a weapon in hand: Axe. " + IF_YOU_LIKE + " " + TONES["uneasy"])
    assert TONES["uneasy"] not in m.memory.transcript[0].text, "how he felt about it is not what happened"


def test_a_gun_is_told_as_one():
    text, _ = noticed("player_armed", {"weapon": "M9", "kind": "gun", "tone": "calm"})
    assert text == "You see that Bob has a weapon in hand: M9 (a gun). " + IF_YOU_LIKE + " " + TONES["calm"]


def test_the_players_new_clothes():
    text, _ = noticed("player_outfit", {"put_on": ["Hat", "Coat"], "took_off": ["Gas Mask"]})
    assert text == ("You see that Bob looks different: they have put on: Hat, Coat; they have taken off: Gas Mask. "
                    + IF_YOU_LIKE)
    text, _ = noticed("player_outfit", {"put_on": {}, "took_off": ["Hat"]})
    assert text == "You see that Bob looks different: they have taken off: Hat. " + IF_YOU_LIKE


def test_a_tone_this_side_does_not_know_is_left_out():
    text, _ = noticed("belongings", {"given": ["Hat"], "tone": "smug"})
    assert text == "Bob has just given you: Hat."


REMARKS = {"belongings": {"given": ["Hat"]}, "player_armed": {"weapon": "Axe"}, "player_outfit": {"put_on": ["Hat"]},
           "player_wounded": {"where": ["Head"]}, "player_bloody": {"amount": "some"}, "player_drunk": {"level": "tipsy"},
           "treated_player": {"outcome": "done", "where": "Neck"}, "was_treated": {"where": ["Neck"]},
           "own_needs": {"need": "hungry"}, "weather": {"what": "rain"}, "musing": {"about": "world"},
           "heard_broadcast": {"source": "tv", "lines": ["Hi."]}, "free_time": {}, "crying": {}, "woken": {"by": "tv"},
           "woke_up": {"hours": 8, "on": "bed"}, "got_supplies": {"what": "water", "outcome": "got"},
           "feeling_sick": {"how": "sick"}}


def test_what_he_notices_is_a_remark_with_a_budget_of_its_own():
    for kind, data in REMARKS.items():
        llm = FakeLLM(*[SAYS] * 3)
        m = mind(llm)
        m.handle(wake(kind, data))
        status = m.budget.status(10.0)
        assert (status["remarks_this_hour"], status["events_this_hour"]) == (1, 0), kind
        assert not any(c.action == "say" for c in m.handle(wake(kind, data))), "over the remarks' cap"
        assert len(talks(llm)) == 1
        m.handle(wake("child_hurt"))
        assert len(talks(llm)) == 2, "urgent things still reach the mind"


def test_every_other_wakeup_is_an_urgent_event_or_an_answer():
    assert {kind for kind, w in WAKEUPS.items() if w.kind == "remark"} == set(REMARKS)
    assert {w.kind for w in WAKEUPS.values()} == {"event", "remark", "talk"}


def test_over_the_budget_his_own_line_has_the_tone():
    llm = FakeLLM()
    m = mind(llm, Limits(events_per_game_hour=9, remarks_per_game_hour=0, calls_per_day=5))
    assert m.handle(wake("player_armed", {"weapon": "Axe", "kind": "melee", "tone": "scared"})) == [
        Command("say_line", {"key": "playerArmed_scared", "vars": {"weapon": "Axe"}})]
    assert m.handle(wake("player_outfit", {"put_on": ["Hat"], "tone": "calm"})) == [
        Command("say_line", {"key": "playerOutfit_calm", "vars": {}})]
    assert m.handle(wake("belongings", {"given": ["Hat"], "tone": "calm"})) == []


def test_what_he_notices_of_the_player_and_around_him():
    cases = [
        ("player_wounded", {"where": ["Left Hand", "Neck"]}, "You see that Bob is bleeding: Left Hand, Neck."),
        ("player_bloody", {"amount": "some"}, "You see blood on Bob. You don't know whose it is."),
        ("player_bloody", {"amount": "lots"}, "You see that Bob is covered in blood. You don't know whose it is."),
        ("player_drunk", {"level": "tipsy"}, "You notice that Bob has been drinking: a bit tipsy."),
        ("player_drunk", {"level": "drunk"}, "You notice that Bob has been drinking: properly drunk."),
        ("own_needs", {"need": "thirsty"}, "You are thirsty, and you have nothing to drink on you."),
        ("own_needs", {"need": "hungry"}, "You are hungry, and you have nothing to eat on you."),
        ("own_needs", {"need": "thirsty", "looked": True},
         "You are thirsty, and you have nothing to drink on you. You went to get water at home, and there was none."),
        ("got_supplies", {"what": "water", "outcome": "got", "room": "kitchen"},
         "You have been to the tap (kitchen): you have water now."),
        ("got_supplies", {"what": "water", "outcome": "none"}, "You went to get water, but you could not get any."),
        ("own_needs", {"need": "hungry", "looked": True},
         "You are hungry, and you have nothing to eat on you. You looked for food at home, and there was none."),
        ("got_supplies", {"what": "food", "outcome": "got", "room": "kitchen", "container": "Fridge", "items": ["Apple", "Pear"]},
         "You have helped yourself to something to eat: Apple, Pear, from the Fridge (kitchen). You have it on you."),
        ("got_supplies", {"what": "food", "outcome": "none"},
         "You looked for something to eat in the whole house, but there is nothing you can eat."),
        ("feeling_sick", {"how": "queasy"}, "You feel a little sick to your stomach."),
        ("feeling_sick", {"how": "sick", "ate": "Stew"},
         "You feel sick, as if you could throw up. Not long before, you ate: Stew. Maybe it was that."),
        ("feeling_sick", {"how": "awful"}, "You feel awful, sicker than you have ever been."),
        ("own_needs", {"need": "tired"}, "You are tired: you have been up too long."),
        ("weather", {"what": "thunder"}, "It is thundering."),
        ("weather", {"what": "rain"}, "It has started to rain."),
        ("weather", {"what": "cold"}, "It is cold where you are."),
    ]
    for kind, data, note in cases:
        text, _ = noticed(kind, {**data, "tone": "calm"})
        assert text == f"{note} {IF_YOU_LIKE} {TONES['calm']}", kind


def test_how_first_aid_went():
    cases = [
        ("treated_player", {"outcome": "done", "where": "Neck"}, "You have just bandaged Bob: Neck."),
        ("treated_player", {"outcome": "no_wound"}, "You wanted to bandage Bob, but you see no wound that needs it."),
        ("treated_player", {"outcome": "no_bandage", "where": "Neck"},
         "You wanted to bandage Bob (Neck), but neither of you has a clean bandage."),
        ("treated_player", {"outcome": "scared"}, "You wanted to bandage Bob, but you are too scared to."),
        ("treated_player", {"outcome": "gave_up", "where": "Neck"},
         "You wanted to bandage Bob (Neck), but could not: they moved, or you could not get to them."),
        ("was_treated", {"where": ["Head", "Neck"]}, "Bob has just bandaged you: Head, Neck."),
    ]
    for kind, data, note in cases:
        text, m = noticed(kind, {**data, "tone": "uneasy"})
        assert text == f"{note} {IF_YOU_LIKE} {TONES['uneasy']}", (kind, data)
        assert m.budget.status(10.0)["remarks_this_hour"] == 1, "not urgent"


def test_a_thought_of_his_own_is_for_him_to_put_in_words():
    for about, words in MUSING_WORDS.items():
        text, _ = noticed("musing", {"about": about, "tone": "calm"})
        assert text == (f"Nothing much is going on, and a thought crosses your mind, about {words.format(player='Bob')}. "
                        f"{MUSE} {TONES['calm']}")
    assert set(MUSING_WORDS) == set(load_schema("Event", "coa/v1")["$defs"]["musing"]["properties"]["about"]["enum"])


def test_a_loud_tv_or_radio_wakes_him_and_he_grumbles():
    for by, words in {"tv": "TV", "radio": "radio"}.items():
        text, _ = noticed("woken", {"by": by, "channel": "PawsTV"})
        assert text == (f"You were asleep, and a loud {words} woke you up. You are going to Bob, if they are in the house. "
                        "Grumble about it, briefly.")
    m = mind(FakeLLM(), Limits(events_per_game_hour=9, remarks_per_game_hour=0, calls_per_day=5))
    assert m.handle(wake("woken", {"by": "tv"})) == [Command("say_line", {"key": "tooLoud", "vars": {}})]


def test_waking_up_by_himself_he_knows_how_he_slept_and_may_choose_what_to_do():
    for on, hours, words in [("bed", 9, "about 9 hours in a bed"), ("seat", 1.5, "about 1.5 hours sitting on a chair or a couch"),
                             ("ground", 1, "about 1 hour on the ground")]:
        text, _ = noticed("woke_up", {"on": on, "hours": hours, "tone": "calm"})
        assert text == (f"You have just woken up by yourself, after {words}. If you are at home, you may choose what to do "
                        f"now (do_at_home). {IF_YOU_LIKE} {TONES['calm']}")
    assert set(SLEPT_WORDS) == set(load_schema("Event", "coa/v1")["$defs"]["sleeps_on"]["enum"])


def test_the_words_for_how_sick_he_is_are_the_games():
    assert set(SICK_WORDS) == set(load_schema("Event", "coa/v1")["$defs"]["feeling_sick"]["properties"]["how"]["enum"])
    m = mind(FakeLLM(), Limits(events_per_game_hour=0, remarks_per_game_hour=9, calls_per_day=5))
    assert m.handle(wake("sickness_hurts")) == [Command("say_line", {"key": "sicknessHurts", "vars": {}})]


def test_a_bite_on_the_player_is_urgent():
    text, m = noticed("player_bitten", {"where": ["Neck"]})
    assert text == "You see a bite on Bob: Neck. You know what a bite can mean."
    assert m.budget.status(10.0)["events_this_hour"] == 1
    m = mind(FakeLLM(), Limits(events_per_game_hour=0, remarks_per_game_hour=9, calls_per_day=5))
    assert m.handle(wake("player_bitten", {"where": ["Neck"]})) == [
        Command("say_line", {"key": "playerBitten", "vars": {}})]


def test_over_the_budget_the_line_is_the_one_for_what_it_is():
    m = mind(FakeLLM(), Limits(events_per_game_hour=9, remarks_per_game_hour=0, calls_per_day=5))
    for kind, data, key in [("own_needs", {"need": "hungry"}, "ownNeeds_hungry_calm"),
                            ("player_drunk", {"level": "drunk"}, "playerDrunk_drunk_calm"),
                            ("weather", {"what": "thunder"}, "weather_thunder_calm"),
                            ("player_wounded", {"where": ["Head"]}, "playerWounded_calm"),
                            ("player_bloody", {"amount": "lots"}, "playerBloody_calm"),
                            ("treated_player", {"outcome": "no_bandage"}, "treatedPlayer_no_bandage_calm"),
                            ("was_treated", {"where": ["Head"]}, "wasTreated_calm"),
                            ("musing", {"about": "silly"}, "musing_silly_calm"),
                            ("woke_up", {"hours": 8, "on": "ground"}, "wokeUp_ground_calm"),
                            ("got_supplies", {"what": "water", "outcome": "got"}, "gotSupplies_got_calm"),
                            ("feeling_sick", {"how": "awful"}, "feelingSick_awful_calm")]:
        assert m.handle(wake(kind, {**data, "tone": "calm"})) == [Command("say_line", {"key": key, "vars": {}})]


def test_small_talk_leaves_the_last_remark_for_what_matters():
    llm = FakeLLM(*[SAYS] * 3)
    m = mind(llm, Limits(events_per_game_hour=9, remarks_per_game_hour=2, calls_per_day=9))
    m.handle(wake("weather", {"what": "rain", "tone": "calm", "minor": True}))
    assert m.handle(wake("player_outfit", {"put_on": ["Hat"], "tone": "calm", "minor": True})) == [
        Command("say_line", {"key": "playerOutfit_calm", "vars": {}})]
    m.handle(wake("player_wounded", {"where": ["Head"], "tone": "calm"}))
    assert len(talks(llm)) == 2
