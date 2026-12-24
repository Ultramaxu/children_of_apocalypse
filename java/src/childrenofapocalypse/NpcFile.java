package childrenofapocalypse;

import java.nio.BufferUnderflowException;
import java.nio.ByteBuffer;
import java.util.ArrayList;
import java.util.Base64;
import java.util.List;
import java.util.Map;
import org.json.JSONArray;
import org.json.JSONException;
import org.json.JSONObject;

/**
 * The NPC body file's format (pure: no game). A NpcBodies record (docs/records.md):
 *
 *   { apiVersion: coa/v1, kind: NpcBodies, metadata: { savedAt },
 *     spec: { worldVersion, bodies: [ { x, y, z, worldVersion, data } ] } }
 *
 * data: the IsoPlayer.save bytes, base64; a body's worldVersion: the game
 * version that wrote them, needed to read them (added within coa/v1: without
 * it, the file's). Its schema: schemas/NpcBodies.v1.json. The old binary file (coa_npcs.bin:
 * "COAN", format 1, world version, count, then x, y, z, length, bytes per
 * body) is read as coa/v0.
 */
public final class NpcFile {
    public static final String KIND = "NpcBodies";
    private static final int LEGACY_MAGIC = 0x434F414E; // "COAN"

    public record Body(float x, float y, float z, int worldVersion, byte[] data) {
        /** The same body, somewhere else. */
        Body at(double newX, double newY, double newZ) {
            return new Body((float) newX, (float) newY, (float) newZ, worldVersion, data);
        }
    }

    public record Bodies(int worldVersion, List<Body> bodies) {}

    private static final Records records = new Records();
    static {
        // v0 (the old binary file) is read into the same spec shape.
        records.register(KIND, "coa/v1", Map.of("coa/v0", new Records.Migration("coa/v1", spec -> spec)),
                Schema.load(KIND, "coa/v1"));
    }

    private NpcFile() {}

    public static String encode(Bodies bodies, long savedAt) {
        return records.wrap(KIND, toSpec(bodies), savedAt).toString(1);
    }

    public static Bodies decode(String json) throws Records.RecordException {
        try {
            return fromSpec(records.read(KIND, new JSONObject(json)).orElseThrow());
        } catch (JSONException | IllegalArgumentException e) {
            throw new Records.RecordException("npc file: not a readable record: " + e.getMessage(), e);
        }
    }

    /** The old binary file, as coa/v0. */
    public static Bodies decodeLegacy(byte[] bytes) throws Records.RecordException {
        try {
            ByteBuffer in = ByteBuffer.wrap(bytes);
            if (in.getInt() != LEGACY_MAGIC) throw new Records.RecordException("npc file: not a COA NPC file");
            int format = in.getInt();
            if (format != 1) throw new Records.RecordException("npc file: unknown binary format " + format);
            int worldVersion = in.getInt();
            int count = in.getInt();
            List<Body> bodies = new ArrayList<>();
            for (int i = 0; i < count; i++) {
                float x = in.getFloat(), y = in.getFloat(), z = in.getFloat();
                byte[] data = new byte[in.getInt()];
                in.get(data);
                bodies.add(new Body(x, y, z, worldVersion, data));
            }
            // No apiVersion: coa/v0. Through text, for the same number types as from a file (the schema check has no floats).
            JSONObject v0 = new JSONObject(toSpec(new Bodies(worldVersion, bodies)).toString());
            return fromSpec(records.read(KIND, v0).orElseThrow());
        } catch (BufferUnderflowException | NegativeArraySizeException e) {
            throw new Records.RecordException("npc file: the old binary file is cut short", e);
        }
    }

    private static JSONObject toSpec(Bodies bodies) {
        JSONArray list = new JSONArray();
        for (Body b : bodies.bodies()) {
            list.put(new JSONObject().put("x", b.x()).put("y", b.y()).put("z", b.z())
                    .put("worldVersion", b.worldVersion())
                    .put("data", Base64.getEncoder().encodeToString(b.data())));
        }
        return new JSONObject().put("worldVersion", bodies.worldVersion()).put("bodies", list);
    }

    /** spec: one that fits the schema. */
    private static Bodies fromSpec(JSONObject spec) {
        int fileVersion = spec.getInt("worldVersion");
        JSONArray list = spec.getJSONArray("bodies");
        List<Body> bodies = new ArrayList<>();
        for (int i = 0; i < list.length(); i++) {
            JSONObject b = list.getJSONObject(i);
            bodies.add(new Body((float) b.getDouble("x"), (float) b.getDouble("y"), (float) b.getDouble("z"),
                    b.optInt("worldVersion", fileVersion), Base64.getDecoder().decode(b.getString("data"))));
        }
        return new Bodies(fileVersion, bodies);
    }
}
