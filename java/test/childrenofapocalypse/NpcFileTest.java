package childrenofapocalypse;

import static childrenofapocalypse.TestMain.*;

import java.nio.ByteBuffer;
import java.util.List;

/** The NPC body file: a NpcBodies record (JSON), and the old binary file (coa/v0). */
class NpcFileTest {
    static NpcFile.Body body(float x, byte... data) {
        return new NpcFile.Body(x, 20.5f, 0f, 253, data);
    }

    static void registerMoved() {
        test("npc file: a body moved is the same one, somewhere else", () -> {
            NpcFile.Body b = body(1f, (byte) 7);
            NpcFile.Body moved = b.at(4.5, 6.5, 1);
            eq(moved, new NpcFile.Body(4.5f, 6.5f, 1f, b.worldVersion(), b.data()), "moved");
        });
    }

    static String oneBody(String fields) {
        return "{ \"worldVersion\": 253, \"bodies\": [ { \"x\": 1, \"y\": 2, \"z\": 0, " + fields + " } ] }";
    }

    static void refused(String spec, String says) {
        String message = fails(Records.RecordException.class, () -> NpcFile.decode(
                "{\"apiVersion\":\"coa/v1\",\"kind\":\"NpcBodies\",\"spec\":" + spec + "}"), spec).getMessage();
        check(message.contains(says), "says '" + says + "': " + message);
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
        test("npc file: any position the game can have is read back", () -> {
            for (float x : new float[] { 0f, -0f, 7f, -12.25f, 10.1f, 0.0001f, 19799.998f, 1e12f }) {
                NpcFile.Bodies back = NpcFile.decode(NpcFile.encode(new NpcFile.Bodies(253, List.of(body(x))), 777));
                check(back.bodies().get(0).x() == x, "x " + x);
            }
        });
        test("npc file: each body keeps the game version that wrote it", () -> {
            // kept from an older game, next to one saved by this game
            NpcFile.Body old = new NpcFile.Body(1f, 2f, 0f, 240, new byte[] { 1 });
            NpcFile.Bodies back = NpcFile.decode(NpcFile.encode(new NpcFile.Bodies(253, List.of(old, body(10.5f))), 777));
            eq(back.bodies().get(0).worldVersion(), 240, "the old one");
            eq(back.bodies().get(1).worldVersion(), 253, "the new one");
        });
        test("npc file: a body from before that has the file's version", () -> {
            String before = "{\"apiVersion\":\"coa/v1\",\"kind\":\"NpcBodies\",\"spec\":{\"worldVersion\":249,"
                    + "\"bodies\":[{\"x\":1,\"y\":2,\"z\":0,\"data\":\"AQ==\"}]}}";
            eq(NpcFile.decode(before).bodies().get(0).worldVersion(), 249, "world version");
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
            eq(bodies.bodies().get(0).worldVersion(), 253, "the body's world version");
        });
        test("npc file: refuses a file from a newer mod", () -> {
            String newer = "{\"apiVersion\":\"coa/v9\",\"kind\":\"NpcBodies\",\"spec\":{}}";
            fails(Records.RecordException.class, () -> NpcFile.decode(newer), "newer");
        });
        test("npc file: a damaged file is refused, saying where: never read as no children", () -> {
            refused("{ \"worldVersion\": 253 }", "at $: ");
            refused("{ \"worldVersion\": 253, \"bodies\": null }", "at $.bodies: ");
            refused("{ \"worldVersion\": 253, \"bodies\": \"x\" }", "at $.bodies: ");
            refused("{ \"worldVersion\": 253, \"bodies\": [], \"bodys\": [] }", "at $.bodys: ");
            refused("{ \"bodies\": [] }", "at $: ");
            refused("{ \"worldVersion\": 253, \"bodies\": [ { \"y\": 2, \"z\": 0, \"data\": \"AQ==\" } ] }", "at $.bodies[0]: ");
            refused(oneBody("\"worldVersion\": \"new\", \"data\": \"AQ==\""), "at $.bodies[0].worldVersion: ");
            refused(oneBody("\"hat\": 1, \"data\": \"AQ==\""), "at $.bodies[0].hat: ");
            refused(oneBody("\"data\": 5"), "at $.bodies[0].data: ");
            refused(oneBody("\"data\": \"%%\""), "not a readable record: ");
        });
        test("npc file: a file without its spec, or not JSON at all, is refused", () -> {
            fails(Records.RecordException.class,
                    () -> NpcFile.decode("{\"apiVersion\":\"coa/v1\",\"kind\":\"NpcBodies\"}"), "no spec");
            fails(Records.RecordException.class, () -> NpcFile.decode("{\"apiVersion\":\"coa/v1\",\"ki"), "cut short");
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
