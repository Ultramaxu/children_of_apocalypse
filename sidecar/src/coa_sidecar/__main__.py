"""coa-sidecar: the child's mind.

  uv run coa-sidecar              the mind on Claude (needs credentials:
                                  `ant auth login`, or ANTHROPIC_API_KEY)
  uv run coa-sidecar --echo       answers pings only, no LLM
"""
from __future__ import annotations

import argparse
from pathlib import Path

from .game import GameLink, UrllibHttp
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
    args = parser.parse_args()

    if args.echo:
        mind, what = EchoMind(), "echo mind"
    else:
        from .adapters.claude import MODEL, ClaudeLLM  # only the Claude mind needs the SDK
        from .minds import TalkingMind
        mind, what = TalkingMind(ClaudeLLM(), persona=args.persona.read_text()), f"{MODEL} mind"

    game = GameLink(UrllibHttp(), base_url=f"http://127.0.0.1:{args.port}")
    print(f"coa-sidecar: {what}, game at 127.0.0.1:{args.port} (Ctrl+C to stop)")
    try:
        Runner(game, mind).run()
    except KeyboardInterrupt:
        print("bye")


if __name__ == "__main__":
    main()
