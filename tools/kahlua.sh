#!/usr/bin/env bash
# The Lua specs on the game's own Lua (Kahlua), without the game running.
#   tools/kahlua.sh
# lua5.1 tests/run.lua is quicker, but the game's Lua is not quite Lua 5.1: what
# passes there can still break in the game (README, "The game's Lua").
# Needs JDK 25 (JAVA_HOME) and the game's jar (PZ_DIR); reads them only.
set -euo pipefail
cd "$(dirname "$0")/.."

PZ_DIR="${PZ_DIR:-/media/games/steamapps/common/ProjectZomboid/projectzomboid}"
JAVA_HOME="${JAVA_HOME:-/usr/lib/jvm/java-25-openjdk}"

# No spec shows this one: the game garbles letters like é or … written in a Lua
# string. In a comment of its own line they do no harm.
if grep -rnP '[^\x00-\x7F]' --include='*.lua' ChildrenOfApocalypse/42/media/lua | grep -vP '^[^:]+:\d+:\s*--'; then
  echo "not ASCII: the game's Lua reads these wrong" >&2
  exit 1
fi

# Nor this one: getPlayer() is whoever the game updated last, and that can be the child.
if grep -rn 'getPlayer()' --include='*.lua' ChildrenOfApocalypse/42/media/lua | grep -v -- '--.*getPlayer()'; then
  echo "getPlayer() can be the child: use getSpecificPlayer(0)" >&2
  exit 1
fi

# The engine looks for its own library, stdlib.lua, in the current folder.
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
cp "$PZ_DIR"/stdlib.* "$work/"
root=$PWD
cd "$work"
"$JAVA_HOME/bin/java" -cp "$PZ_DIR/projectzomboid.jar" "$root/tools/kahlua/Specs.java" "$root"
