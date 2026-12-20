package childrenofapocalypse;

import static childrenofapocalypse.TestMain.*;

import java.nio.ByteBuffer;
import java.util.List;

/** The NPC body file: a NpcBodies record (JSON), and the old binary file (coa/v0). */
class NpcFileTest {
    static NpcFile.Body body(float x, byte... data) {
        return new NpcFile.Body(x, 20.5f, 0f, data);
    }

    static void register() {
        test("npc file: bodies round-trip through the NpcBodies record", () -> {
            String json = NpcFile.encode(new NpcFile.Bodies(253, List.of(body(10.5f, (byte) 1, (byte) 2, (byte) 255))), 777);
            NpcFile.Bodies back = NpcFile.decode(json);
            eq(back.worldVersion(), 253, "world version");
            eq(back.bodies().size(), 1, "one body");
            NpcFile.Body b = back.bodies().get(0);
            eq(b.x() + "," + b.y() + "," + b.z(), "10.5,20.5,0.0", "position");
            eq(java.util.Arrays.toString(b.data()), "[1, 2, -1]", "data, bytes as they were");
        });
        test("npc file: it is a coa/v1 NpcBodies record", () -> {
            org.json.JSONObject r = new org.json.JSONObject(NpcFile.encode(new NpcFile.Bodies(253, List.of()), 777));
            eq(r.getString("apiVersion"), "coa/v1", "version");
            eq(r.getString("kind"), "NpcBodies", "kind");
            eq(r.getJSONObject("metadata").getLong("savedAt"), 777, "savedAt");
        });
        test("npc file: reads the old binary file (coa/v0)", () -> {
            // magic "COAN", format 1, world version, count, then x, y, z, length, bytes
            ByteBuffer old = ByteBuffer.allocate(16 + 16 + 3);
            old.putInt(0x434F414E).putInt(1).putInt(253).putInt(1);
            old.putFloat(10.5f).putFloat(20.5f).putFloat(0f).putInt(3).put(new byte[] { 7, 8, 9 });
            NpcFile.Bodies bodies = NpcFile.decodeLegacy(old.array());
            eq(bodies.worldVersion(), 253, "world version");
            eq(java.util.Arrays.toString(bodies.bodies().get(0).data()), "[7, 8, 9]", "data");
        });
        test("npc file: refuses a file from a newer mod", () -> {
            String newer = "{\"apiVersion\":\"coa/v9\",\"kind\":\"NpcBodies\",\"spec\":{}}";
            fails(Records.RecordException.class, () -> NpcFile.decode(newer), "newer");
        });
        test("npc file: refuses an old binary file that is not ours", () -> {
            Records.RecordException e = fails(Records.RecordException.class,
                    () -> NpcFile.decodeLegacy(new byte[] { 1, 2, 3, 4, 5, 6, 7, 8 }), "junk");
            check(e.getMessage().contains("not a COA NPC file"), e.getMessage());
        });
        test("npc file: refuses an old binary file of another format", () -> {
            ByteBuffer other = ByteBuffer.allocate(16).putInt(0x434F414E).putInt(2).putInt(253).putInt(0);
            Records.RecordException e = fails(Records.RecordException.class,
                    () -> NpcFile.decodeLegacy(other.array()), "format 2");
            check(e.getMessage().contains("unknown binary format 2"), e.getMessage());
        });
    }
}
