#!/usr/bin/env bash
# Build the Java half of the mod into ChildrenOfApocalypse/42/media/java/.
#   java/build.sh        build the jar
#   java/build.sh test   run the tests in java/test (no jar)
# Needs JDK 25 (the game runs Java 25). Override paths with PZ_DIR / JAVA_HOME.
set -euo pipefail
cd "$(dirname "$0")"

PZ_DIR="${PZ_DIR:-/media/games/steamapps/common/ProjectZomboid/projectzomboid}"
JAVA_HOME="${JAVA_HOME:-/usr/lib/jvm/java-25-openjdk}"
OUT=../ChildrenOfApocalypse/42/media/java/ChildrenOfApocalypse.jar
CP="$PZ_DIR/projectzomboid.jar:$PZ_DIR/ZombieBuddy.jar"

rm -rf build && mkdir -p build/classes "$(dirname "$OUT")"
"$JAVA_HOME/bin/javac" --release 25 -cp "$CP" -d build/classes $(find src -name '*.java')

if [ "${1:-}" = "test" ]; then
  # The pure parts (records, file formats), with the game's jar for org.json.
  mkdir -p build/test
  "$JAVA_HOME/bin/javac" --release 25 -cp "$CP:build/classes" -d build/test $(find test -name '*.java')
  exec "$JAVA_HOME/bin/java" -cp "$CP:build/classes:build/test" childrenofapocalypse.TestMain
fi

"$JAVA_HOME/bin/jar" --create --file "$OUT" -C build/classes .
echo "built $OUT"
