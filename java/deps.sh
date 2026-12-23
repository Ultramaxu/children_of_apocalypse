# The one library in the mod's jar, for java/build.sh and tools/pitest.sh (source it):
# dev.harrel:json-schema (MIT, licenses/), which checks records against their
# JSON Schemas with the game's own org.json. Fetched once from Maven Central
# into $XDG_CACHE_HOME/coa-java, and refused unless it is the very file below.
# Sets SCHEMA_JAR.
SCHEMA_VERSION=1.9.1
SCHEMA_SHA256=9f448b1142e9805f91f926e709206f1402f11a75da4dee729d98c77194030285
SCHEMA_JAR="${XDG_CACHE_HOME:-$HOME/.cache}/coa-java/json-schema-$SCHEMA_VERSION.jar"

if [ ! -f "$SCHEMA_JAR" ]; then
  echo "fetching $(basename "$SCHEMA_JAR")"
  mkdir -p "$(dirname "$SCHEMA_JAR")"
  curl -fsSL "https://repo1.maven.org/maven2/dev/harrel/json-schema/$SCHEMA_VERSION/json-schema-$SCHEMA_VERSION.jar" -o "$SCHEMA_JAR.part"
  mv "$SCHEMA_JAR.part" "$SCHEMA_JAR"
fi
if ! echo "$SCHEMA_SHA256  $SCHEMA_JAR" | sha256sum --check --status; then
  echo "checksum mismatch: $SCHEMA_JAR (delete it to fetch it again)" >&2
  exit 1
fi
