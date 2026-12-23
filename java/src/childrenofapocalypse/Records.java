package childrenofapocalypse;

import java.util.HashMap;
import java.util.Map;
import java.util.Optional;
import java.util.function.UnaryOperator;
import java.util.regex.Matcher;
import java.util.regex.Pattern;
import org.json.JSONObject;

/**
 * Versioned records with migrations (docs/records.md), the Java side.
 * Mirrors COA/lib/Records.lua and coa_sidecar/records.py: an envelope
 * { apiVersion, kind, metadata, spec }; older records migrated step by step
 * on read; data from before records is coa/v0; a record newer than the code
 * is refused (and must not be overwritten). So is one that does not fit its
 * kind's JSON Schema: damaged, or edited by hand.
 */
public final class Records {
    public static final String LEGACY = "coa/v0";
    private static final Pattern VERSION = Pattern.compile("coa/v(\\d+)");

    /** One step: from a version to the next. */
    public record Migration(String to, UnaryOperator<JSONObject> migrate) {}

    /** A record that can't be read: newer than the code, wrong kind, broken. */
    public static class RecordException extends Exception {
        public RecordException(String message) { super(message); }
        public RecordException(String message, Throwable cause) { super(message, cause); }
    }

    private record Kind(String current, Map<String, Migration> migrations, Optional<Schema> schema) {}

    private final Map<String, Kind> kinds = new HashMap<>();

    /** Without a schema, any spec is taken. */
    public void register(String kind, String current, Map<String, Migration> migrations) {
        register(kind, current, migrations, Optional.empty());
    }

    /** schema: of the spec at the current version. */
    public void register(String kind, String current, Map<String, Migration> migrations, Schema schema) {
        register(kind, current, migrations, Optional.of(schema));
    }

    private void register(String kind, String current, Map<String, Migration> migrations, Optional<Schema> schema) {
        if (number(current).isEmpty()) throw new IllegalArgumentException("records: bad version " + current);
        kinds.put(kind, new Kind(current, Map.copyOf(migrations), schema));
    }

    public JSONObject wrap(String kind, JSONObject spec, long savedAt) {
        Kind k = kinds.get(kind);
        if (k == null) throw new IllegalArgumentException("records: unknown kind " + kind);
        return new JSONObject().put("apiVersion", k.current()).put("kind", kind)
                .put("metadata", new JSONObject().put("savedAt", savedAt)).put("spec", spec);
    }

    /** The spec of a saved record at the current version, migrating as needed. */
    public Optional<JSONObject> read(String kind, JSONObject saved) throws RecordException {
        Kind k = kinds.get(kind);
        if (k == null) throw new RecordException("records: unknown kind " + kind);
        String version;
        JSONObject spec;
        if (!saved.has("apiVersion")) {
            version = LEGACY; // from before records: the whole object is the spec
            spec = saved;
        } else {
            if (!kind.equals(saved.optString("kind"))) {
                throw new RecordException("records: expected " + kind + ", found " + saved.optString("kind"));
            }
            version = saved.getString("apiVersion");
            spec = saved.optJSONObject("spec", new JSONObject());
        }
        int n = number(version).orElseThrow(() -> new RecordException("records: bad version for " + kind));
        if (n > number(k.current()).orElseThrow()) {
            throw new RecordException("records: " + kind + " " + version + " is newer than this mod (" + k.current() + ")");
        }
        while (!version.equals(k.current())) {
            Migration step = k.migrations().get(version);
            if (step == null) throw new RecordException("records: no migration for " + kind + " from " + version);
            try {
                spec = step.migrate().apply(spec);
            } catch (RuntimeException e) { // a migration is code too: report, don't crash
                throw new RecordException("records: migrating " + kind + " from " + version + ": " + e, e);
            }
            version = step.to();
        }
        JSONObject current = spec;
        Optional<String> problem = k.schema().flatMap(schema -> schema.problem(current));
        if (problem.isPresent()) {
            throw new RecordException("records: " + kind + " does not fit its schema at " + problem.get());
        }
        return Optional.of(spec);
    }

    private static Optional<Integer> number(String version) {
        Matcher m = VERSION.matcher(version);
        return m.matches() ? Optional.of(Integer.parseInt(m.group(1))) : Optional.empty();
    }
}
