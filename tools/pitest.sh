#!/usr/bin/env bash
# Mutation testing for the Java half's pure classes (Records, Schema, Commands, NpcFile, KeptBodies, Proportions) with Pitest.
#   tools/pitest.sh            report in java/build/pitest-report/index.html
# The rest of the Java half talks to the game and is tried in the game, not here.
#
# Pitest runs JUnit tests: java/pitest/PitestTests.java hands it the mod's own
# tests (TestMain). Pitest and JUnit are fetched once from Maven Central into
# $XDG_CACHE_HOME/coa-pitest (checked against Maven's SHA-1); nothing of them
# goes into the mod. Needs JDK 25 (JAVA_HOME) and the game's jars (PZ_DIR).
set -euo pipefail
cd "$(dirname "$0")/../java"

PZ_DIR="${PZ_DIR:-/media/games/steamapps/common/ProjectZomboid/projectzomboid}"
JAVA_HOME="${JAVA_HOME:-/usr/lib/jvm/java-25-openjdk}"
CACHE="${XDG_CACHE_HOME:-$HOME/.cache}/coa-pitest"
MAVEN=https://repo1.maven.org/maven2

PITEST=1.31.0
PITEST_JUNIT5=1.2.2
JUPITER=5.11.4
PLATFORM=1.11.4
JARS=(
  "org/pitest/pitest/$PITEST/pitest-$PITEST.jar"
  "org/pitest/pitest-entry/$PITEST/pitest-entry-$PITEST.jar"
  "org/pitest/pitest-command-line/$PITEST/pitest-command-line-$PITEST.jar"
  "org/pitest/pitest-html-report/$PITEST/pitest-html-report-$PITEST.jar"
  "org/apache/commons/commons-text/1.14.0/commons-text-1.14.0.jar"
  "org/apache/commons/commons-lang3/3.18.0/commons-lang3-3.18.0.jar"
  "org/pitest/pitest-junit5-plugin/$PITEST_JUNIT5/pitest-junit5-plugin-$PITEST_JUNIT5.jar"
  "org/junit/jupiter/junit-jupiter-api/$JUPITER/junit-jupiter-api-$JUPITER.jar"
  "org/junit/jupiter/junit-jupiter-engine/$JUPITER/junit-jupiter-engine-$JUPITER.jar"
  "org/junit/platform/junit-platform-commons/$PLATFORM/junit-platform-commons-$PLATFORM.jar"
  "org/junit/platform/junit-platform-engine/$PLATFORM/junit-platform-engine-$PLATFORM.jar"
  "org/junit/platform/junit-platform-launcher/$PLATFORM/junit-platform-launcher-$PLATFORM.jar"
  "org/opentest4j/opentest4j/1.3.0/opentest4j-1.3.0.jar"
  "org/apiguardian/apiguardian-api/1.1.2/apiguardian-api-1.1.2.jar"
)

mkdir -p "$CACHE"
tool_cp=""
for jar in "${JARS[@]}"; do
  file="$CACHE/$(basename "$jar")"
  if [ ! -f "$file" ]; then
    echo "fetching $(basename "$jar")"
    curl -fsSL "$MAVEN/$jar" -o "$file.part"
    want=$(curl -fsSL "$MAVEN/$jar.sha1" | cut -c1-40)
    got=$(sha1sum "$file.part" | cut -c1-40)
    if [ "$want" != "$got" ]; then
      rm -f "$file.part"
      echo "checksum mismatch for $(basename "$jar")" >&2
      exit 1
    fi
    mv "$file.part" "$file"
  fi
  tool_cp="$tool_cp${tool_cp:+:}$file"
done

source ./deps.sh
GAME_CP="$PZ_DIR/projectzomboid.jar:$PZ_DIR/ZombieBuddy.jar:$SCHEMA_JAR"
OUT=build/pitest
rm -rf "$OUT" && mkdir -p "$OUT/classes" "$OUT/test"
"$JAVA_HOME/bin/javac" --release 25 -cp "$GAME_CP" -d "$OUT/classes" $(find src -name '*.java')
cp -r resources/. "$OUT/classes/"
cp ../sidecar/src/coa_sidecar/schemas/Command.v1.json "$OUT/classes/childrenofapocalypse/schemas/"
"$JAVA_HOME/bin/javac" --release 25 -cp "$GAME_CP:$OUT/classes:$tool_cp" -d "$OUT/test" \
  $(find test pitest -name '*.java')

# Pitest's classPath: what the tests run with (commas between entries).
run_cp="$OUT/classes,$OUT/test,$PZ_DIR/projectzomboid.jar,$SCHEMA_JAR,${tool_cp//:/,}"
# Its own temp folder: the workers load an agent jar from there.
mkdir -p "$OUT/tmp"
"$JAVA_HOME/bin/java" -Djava.io.tmpdir="$OUT/tmp" -cp "$tool_cp" org.pitest.mutationtest.commandline.MutationCoverageReport \
  --reportDir build/pitest-report \
  --targetClasses 'childrenofapocalypse.Records,childrenofapocalypse.Records$*,childrenofapocalypse.Schema,childrenofapocalypse.Commands,childrenofapocalypse.NpcFile,childrenofapocalypse.NpcFile$*,childrenofapocalypse.KeptBodies,childrenofapocalypse.Proportions,childrenofapocalypse.Proportions$*' \
  --jvmArgs "-Djava.io.tmpdir=$OUT/tmp" \
  --targetTests childrenofapocalypse.PitestTests \
  --sourceDirs src \
  --classPath "$run_cp" \
  --mutators STRONGER \
  --outputFormats HTML,CSV \
  --timestampedReports=false \
  "$@"
echo "report: java/build/pitest-report/index.html"
