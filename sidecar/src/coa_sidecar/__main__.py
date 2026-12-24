"""coa-sidecar: the child's mind.

  uv run coa-sidecar              the mind on Claude (needs credentials:
                                  `ant auth login`, or ANTHROPIC_API_KEY)
  uv run coa-sidecar --echo       answers pings only, no LLM

His memories are kept per save in --data-dir (default
$XDG_DATA_HOME/coa-sidecar, i.e. ~/.local/share/coa-sidecar), and the day's
count of LLM calls (the budget) beside them.
"""
from __future__ import annotations

import argparse
from pathlib import Path

from .budget import Budget, FileBudgetStore, InMemoryBudgetStore, Limits
from .game import GameLink, UrllibHttp
from .memory import FileMemoryStore, InMemoryStore, default_data_dir
from .minds import EchoMind
from .runner import Runner

DEFAULT_PERSONA = Path(__file__).resolve().parents[2] / "persona" / "child.md"


def main() -> None:
    parser = argparse.ArgumentParser(prog="coa-sidecar", description=__doc__,
                                     formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("--port", type=int, default=7124, help="the game's bridge port (default 7124)")
    parser.add_argument("--echo", action="store_true", help="echo mind: answers pings, no LLM")
    parser.add_argument("--persona", type=Path, default=DEFAULT_PERSONA,
                        help=f"the child's persona file (default {DEFAULT_PERSONA})")
    parser.add_argument("--data-dir", type=Path, default=default_data_dir(),
                        help="where his memories are kept, per save (default %(default)s)")
    parser.add_argument("--no-memory", action="store_true",
                        help="keep memories only while the sidecar runs (nothing written)")
    parser.add_argument("--events-per-hour", type=int, default=Limits.events_per_game_hour,
                        help="LLM calls he may start himself on urgent things (someone hurt, many zombies, ...) "
                             "per in-game hour (default %(default)s)")
    parser.add_argument("--remarks-per-hour", type=int, default=Limits.remarks_per_game_hour,
                        help="LLM calls he may start himself on what he notices (your wounds, your clothes, "
                             "his needs, the weather, ...) per in-game hour (default %(default)s)")
    parser.add_argument("--calls-per-day", type=int, default=Limits.calls_per_day,
                        help="LLM calls per real-world day, all included (default: no cap)")
    args = parser.parse_args()

    if args.echo:
        mind, what = EchoMind(), "echo mind"
    else:
        from .adapters.claude import MODEL, ClaudeLLM  # only the Claude mind needs the SDK
        from .minds import TalkingMind
        store = InMemoryStore() if args.no_memory else FileMemoryStore(args.data_dir)
        limits = Limits(events_per_game_hour=args.events_per_hour, remarks_per_game_hour=args.remarks_per_hour,
                        calls_per_day=args.calls_per_day)
        budget = Budget(limits, store=InMemoryBudgetStore() if args.no_memory else FileBudgetStore(args.data_dir))
        mind = TalkingMind(ClaudeLLM(), persona=args.persona.read_text(), memory=store, budget=budget)
        irl_llm_calls_budget_per_Day = f"{limits.calls_per_day} call(s) per day" if limits.calls_per_day is not None else "unlimited calls per day"
        what = (f"{MODEL} mind, memories " + ("not kept" if args.no_memory else f"in {args.data_dir}")
                + f", budget {limits.events_per_game_hour} event call(s) and "
                  f"{limits.remarks_per_game_hour} remark call(s) per game hour, "
                +  irl_llm_calls_budget_per_Day)

    game = GameLink(UrllibHttp(), base_url=f"http://127.0.0.1:{args.port}")
    print(f"coa-sidecar: {what}, game at 127.0.0.1:{args.port} (Ctrl+C to stop)")
    try:
        Runner(game, mind).run()
    except KeyboardInterrupt:
        print("bye")


if __name__ == "__main__":
    main()
