package childrenofapocalypse;

import dev.harrel.jsonschema.Error;
import dev.harrel.jsonschema.Validator;
import dev.harrel.jsonschema.ValidatorFactory;
import dev.harrel.jsonschema.providers.OrgJsonNode;
import java.io.IOException;
import java.io.InputStream;
import java.io.UncheckedIOException;
import java.net.URI;
import java.nio.charset.StandardCharsets;
import java.util.List;
import java.util.Optional;
import org.json.JSONObject;

/**
 * The JSON Schema of a kind's spec (pure: no game). The files are in
 * java/resources/childrenofapocalypse/schemas/, one per kind and version (the
 * mind's commands: in the sidecar).
 * The library (dev.harrel:json-schema) is in the mod's jar: java/build.sh.
 */
public final class Schema {
    private final Validator validator =
            new ValidatorFactory().withJsonNodeFactory(new OrgJsonNode.Factory()).createValidator();
    private final URI id;

    private Schema(JSONObject schema) {
        id = validator.registerSchema(schema);
    }

    /** Throws when the schema is wrong itself. */
    public static Schema of(JSONObject schema) {
        return new Schema(schema);
    }

    /** The schema shipped with the mod for a kind at a version (coa/vN). */
    public static Schema load(String kind, String version) {
        String name = "schemas/" + kind + "." + version.replace("coa/", "") + ".json";
        try (InputStream in = Schema.class.getResourceAsStream(name)) {
            if (in == null) throw new IllegalArgumentException("schema: no " + name); // the JDK's null: not there
            return of(new JSONObject(new String(in.readAllBytes(), StandardCharsets.UTF_8)));
        } catch (IOException e) {
            throw new UncheckedIOException(e);
        }
    }

    /** Where the spec does not fit, and why: "$.bodies[0].x: ...". Empty when it fits. */
    public Optional<String> problem(JSONObject spec) {
        List<Error> errors = validator.validate(id, spec).getErrors();
        return errors.stream().findFirst().map(e -> path(e.getInstanceLocation()) + ": " + why(e));
    }

    private static String why(Error e) {
        // The library's null: no keyword, the value is simply not allowed (additionalProperties: false).
        return e.getKeyword() == null ? "unknown field" : e.getError();
    }

    /** /bodies/0/x as $.bodies[0].x, the way the sidecar says it. */
    private static String path(String pointer) {
        return "$" + pointer.replaceAll("/(\\d+)", "[$1]").replace('/', '.');
    }
}
