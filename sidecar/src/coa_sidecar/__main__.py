"""coa-sidecar: the child's mind. Run: uv run coa-sidecar --echo"""
from __future__ import annotations

import argparse

from .game import GameLink, UrllibHttp
from .minds import EchoMind
from .runner import Runner


def main() -> None:
    parser = argparse.ArgumentParser(prog="coa-sidecar", description=__doc__)
    parser.add_argument("--port", type=int, default=7124, help="the game's bridge port (default 7124)")
    parser.add_argument("--echo", action="store_true",
                        help="echo mind: answers pings, no LLM (the only mind for now)")
    args = parser.parse_args()
    game = GameLink(UrllibHttp(), base_url=f"http://127.0.0.1:{args.port}")
    print(f"coa-sidecar: echo mind, game at 127.0.0.1:{args.port} (Ctrl+C to stop)")
    try:
        Runner(game, EchoMind()).run()
    except KeyboardInterrupt:
        print("bye")


if __name__ == "__main__":
    main()
