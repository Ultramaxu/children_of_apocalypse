package childrenofapocalypse;

import static childrenofapocalypse.TestMain.*;

import java.util.Map;
import org.json.JSONObject;

/** Versioned records (docs/records.md), the Java side. */
class RecordsTest {
    static Records registry() {
        Records r = new Records();
        r.register("Mood", "coa/v2", Map.of(
                "coa/v0", new Records.Migration("coa/v1", s -> new JSONObject().put("fear", s.getDouble("scared"))),
                "coa/v1", new Records.Migration("coa/v2", s -> new JSONObject().put("alert", s.getDouble("fear") * 100))));
        return r;
    }

    static Records withSchema(java.util.function.UnaryOperator<JSONObject> migrate) {
        Records r = new Records();
        r.register("Mood", "coa/v2", Map.of("coa/v1", new Records.Migration("coa/v2", migrate)),
                Schema.of(new JSONObject(SchemaTest.MOOD)));
        return r;
    }

    static JSONObject mood(String version, String spec) {
        return new JSONObject().put("apiVersion", version).put("kind", "Mood").put("spec", new JSONObject(spec));
    }

    static void register() {
        test("records: a bad current version is refused when registering", () -> {
            IllegalArgumentException e = fails(IllegalArgumentException.class,
                    () -> new Records().register("X", "v1", Map.of()), "register");
            check(e.getMessage().contains("bad version v1"), e.getMessage());
        });
        test("records: wrapping an unknown kind is refused", () -> {
            IllegalArgumentException e = fails(IllegalArgumentException.class,
                    () -> registry().wrap("Nope", new JSONObject(), 0), "wrap");
            check(e.getMessage().contains("unknown kind Nope"), e.getMessage());
        });
        test("records: reading an unknown kind is refused", () -> {
            Records.RecordException e = fails(Records.RecordException.class,
                    () -> registry().read("Nope", new JSONObject()), "read");
            check(e.getMessage().contains("unknown kind Nope"), e.getMessage());
        });
        test("records: a record with a bad version is refused", () -> {
            JSONObject bad = new JSONObject().put("apiVersion", "v1").put("kind", "Mood").put("spec", new JSONObject());
            Records.RecordException e = fails(Records.RecordException.class, () -> registry().read("Mood", bad), "bad");
            check(e.getMessage().contains("bad version for Mood"), e.getMessage());
        });
        test("records: wraps a spec at the current version", () -> {
            JSONObject w = registry().wrap("Mood", new JSONObject().put("alert", 12), 1234);
            eq(w.getString("apiVersion"), "coa/v2", "version");
            eq(w.getString("kind"), "Mood", "kind");
            eq(w.getJSONObject("metadata").getLong("savedAt"), 1234, "savedAt");
            eq(w.getJSONObject("spec").getInt("alert"), 12, "spec");
        });
        test("records: reads a current record as it is", () -> {
            Records r = registry();
            eq(r.read("Mood", r.wrap("Mood", new JSONObject().put("alert", 12), 0)).orElseThrow().getInt("alert"), 12, "alert");
        });
        test("records: migrates an older record step by step", () -> {
            JSONObject old = new JSONObject().put("apiVersion", "coa/v1").put("kind", "Mood")
                    .put("spec", new JSONObject().put("fear", 0.5));
            eq(registry().read("Mood", old).orElseThrow().getDouble("alert"), 50.0, "alert");
        });
        test("records: data from before records is coa/v0", () -> {
            eq(registry().read("Mood", new JSONObject().put("scared", 0.25)).orElseThrow().getDouble("alert"), 25.0, "alert");
        });
        test("records: a record newer than the code is refused", () -> {
            JSONObject newer = new JSONObject().put("apiVersion", "coa/v9").put("kind", "Mood").put("spec", new JSONObject());
            Records.RecordException e = fails(Records.RecordException.class, () -> registry().read("Mood", newer), "newer");
            check(e.getMessage().contains("newer"), e.getMessage());
        });
        test("records: another kind is refused", () -> {
            JSONObject other = new JSONObject().put("apiVersion", "coa/v2").put("kind", "Orders").put("spec", new JSONObject());
            fails(Records.RecordException.class, () -> registry().read("Mood", other), "kind");
        });
        test("records: a missing step is reported", () -> {
            Records r = new Records();
            r.register("Gap", "coa/v2", Map.of());
            JSONObject v1 = new JSONObject().put("apiVersion", "coa/v1").put("kind", "Gap").put("spec", new JSONObject());
            String message = fails(Records.RecordException.class, () -> r.read("Gap", v1), "gap").getMessage();
            check(message.contains("no migration for Gap from coa/v1"), message);
        });
        test("records: a spec that does not fit its schema is refused, saying where", () -> {
            Records r = withSchema(s -> s);
            eq(r.read("Mood", mood("coa/v2", "{ \"alert\": 1 }")).orElseThrow().getInt("alert"), 1, "one that fits");
            eq(fails(Records.RecordException.class, () -> r.read("Mood", mood("coa/v2", "{ \"alert\": \"high\" }")), "high").getMessage(),
                    "records: Mood does not fit its schema at $.alert: Value is [string] but should be [number]", "message");
        });
        test("records: the schema is for the current version, so it is checked after migrating", () -> {
            JSONObject old = mood("coa/v1", "{ \"fear\": 3 }");
            eq(withSchema(s -> new JSONObject().put("alert", s.getInt("fear"))).read("Mood", old).orElseThrow().getInt("alert"), 3, "migrated");
            fails(Records.RecordException.class, () -> withSchema(s -> s).read("Mood", old), "migrated badly");
        });
        test("records: a failing migration is a record error", () -> {
            Records r = new Records();
            r.register("Bad", "coa/v1", Map.of("coa/v0", new Records.Migration("coa/v1", s -> { throw new IllegalStateException("boom"); })));
            check(fails(Records.RecordException.class, () -> r.read("Bad", new JSONObject().put("x", 1)), "bad")
                    .getMessage().contains("boom"), "says why");
        });
    }
}
