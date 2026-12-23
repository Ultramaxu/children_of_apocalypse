package childrenofapocalypse;

import java.util.Optional;
import org.json.JSONException;
import org.json.JSONObject;

/**
 * Checks what the mind sends (pure: no game) against the schema the sidecar
 * has too: sidecar/src/coa_sidecar/schemas/Command.v1.json, copied into the
 * jar by the build. Lua makes the reply (COA/app/Bridge.lua).
 */
public final class Commands {
    private static final Schema schema = Schema.load("Command", "coa/v1");

    private Commands() {}

    /** Where a command does not fit, and why; empty when it fits. */
    public static Optional<String> problem(String json) {
        try {
            return schema.problem(new JSONObject(json));
        } catch (JSONException e) {
            return Optional.of("$: not a JSON object: " + e.getMessage());
        }
    }
}
