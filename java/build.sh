#!/usr/bin/env bash
# Build the Java half of the mod into ChildrenOfApocalypse/42/media/java/.
#   java/build.sh        build the jar
#   java/build.sh test   run the tests in java/test (no jar)
# Needs JDK 25 (the game runs Java 25). Override paths with PZ_DIR / JAVA_HOME.
# The first build fetches the JSON Schema library that goes into the jar (deps.sh).
set -euo pipefail
cd "$(dirname "$0")"

PZ_DIR="${PZ_DIR:-/media/games/steamapps/common/ProjectZomboid/projectzomboid}"
JAVA_HOME="${JAVA_HOME:-/usr/lib/jvm/java-25-openjdk}"
OUT=../ChildrenOfApocalypse/42/media/java/ChildrenOfApocalypse.jar
source ./deps.sh
CP="$PZ_DIR/projectzomboid.jar:$PZ_DIR/ZombieBuddy.jar:$SCHEMA_JAR"

rm -rf build && mkdir -p build/classes "$(dirname "$OUT")"
"$JAVA_HOME/bin/javac" --release 25 -cp "$CP" -d build/classes $(find src -name '*.java')
cp -r resources/. build/classes/
# The mind's commands have one schema, in the sidecar: both sides use it.
cp ../sidecar/src/coa_sidecar/schemas/Command.v1.json build/classes/childrenofapocalypse/schemas/

if [ "${1:-}" = "test" ]; then
  # The pure parts (records, file formats), with the game's jar for org.json.
  mkdir -p build/test
  "$JAVA_HOME/bin/javac" --release 25 -cp "$CP:build/classes" -d build/test $(find test -name '*.java')
  exec "$JAVA_HOME/bin/java" -cp "$CP:build/classes:build/test" childrenofapocalypse.TestMain
fi

# The library goes in as it is, with its licence.
(cd build/classes && "$JAVA_HOME/bin/jar" --extract --file "$SCHEMA_JAR" && rm -rf META-INF)
mkdir -p build/classes/META-INF/licenses && cp licenses/* build/classes/META-INF/licenses/
"$JAVA_HOME/bin/jar" --create --file "$OUT" -C build/classes .
echo "built $OUT"
