package childrenofapocalypse;

import static childrenofapocalypse.TestMain.*;

import java.util.Optional;
import org.json.JSONObject;

/** JSON Schemas of the records' specs. */
class SchemaTest {
    static final String MOOD = """
            { "$schema": "https://json-schema.org/draft/2020-12/schema",
              "type": "object", "additionalProperties": false, "required": ["alert"],
              "properties": {
                "alert": { "type": "number" },
                "past": { "type": "array", "items": { "type": "object", "additionalProperties": false,
                                                      "properties": { "hope": { "type": "number" } } } } } }""";

    static Optional<String> problem(String spec) {
        return Schema.of(new JSONObject(MOOD)).problem(new JSONObject(spec));
    }

    static void register() {
        test("schema: what fits has no problem", () -> {
            eq(problem("{ \"alert\": 1, \"past\": [ { \"hope\": 2.5 } ] }"), Optional.empty(), "problem");
        });
        test("schema: says where it does not fit, and why", () -> {
            eq(problem("{ \"alert\": \"high\" }").orElseThrow(),
                    "$.alert: Value is [string] but should be [number]", "a field");
            eq(problem("{ \"alert\": 1, \"past\": [ {}, { \"hope\": \"x\" } ] }").orElseThrow(),
                    "$.past[1].hope: Value is [string] but should be [number]", "in a list");
            eq(problem("{}").orElseThrow(),
                    "$: Object does not have some of the required properties [alert]", "missing");
        });
        test("schema: an unknown field is a problem", () -> {
            eq(problem("{ \"alert\": 1, \"luck\": 2 }").orElseThrow(), "$.luck: unknown field", "unknown");
        });
        test("schema: one that is wrong itself is noticed at once", () -> {
            fails(RuntimeException.class, () -> Schema.of(new JSONObject("{ \"type\": \"nonsense\" }")), "nonsense");
        });
        test("schema: the one shipped for the body file is there", () -> {
            Schema bodies = Schema.load("NpcBodies", "coa/v1");
            eq(bodies.problem(new JSONObject("{ \"worldVersion\": 253, \"bodies\": [] }")), Optional.empty(), "no children");
            check(bodies.problem(new JSONObject()).isPresent(), "an empty object does not fit");
        });
        test("schema: a kind without a schema file is noticed at once", () -> {
            IllegalArgumentException e = fails(IllegalArgumentException.class, () -> Schema.load("Nope", "coa/v1"), "load");
            check(e.getMessage().contains("Nope.v1.json"), e.getMessage());
        });
    }
}
