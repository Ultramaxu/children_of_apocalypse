package childrenofapocalypse;

import static childrenofapocalypse.TestMain.*;

import java.util.Arrays;
import java.util.HashMap;
import java.util.Map;

/** A child's proportions: bone offsets shrunk for drawing, then put back. */
class ProportionsTest {
    /** A skeleton in memory: bone names and their offsets from their parents. */
    static final class FakeBones implements Proportions.Bones {
        final String[] names;
        final float[][] pos;

        FakeBones(String[] names, float[][] pos) {
            this.names = names;
            this.pos = pos;
        }

        public int count() { return names.length; }
        public String name(int i) { return names[i]; }
        public void position(int i, float[] out) { System.arraycopy(pos[i], 0, out, 0, 3); }
        public void setPosition(int i, float x, float y, float z) { pos[i] = new float[] { x, y, z }; }

        String show() { return Arrays.deepToString(pos); }
    }

    static FakeBones skeleton() {
        return new FakeBones(
                new String[] { "Bip01", "Bip01_L_Forearm", "Bip01_HeadNub" },
                new float[][] { { 0.5f, -0.25f, 1f }, { 0.5f, 0f, 0f }, { 0.25f, 0f, 0.125f } });
    }

    static Proportions child() {
        return new Proportions(0.5f, Map.of("Bip01", 0.75f, "Bip01_L_Forearm", 0.25f));
    }

    static void register() {
        test("proportions: each bone's offset is scaled by its own factor", () -> {
            FakeBones b = skeleton();
            child().shrink(b);
            eq(Arrays.toString(b.pos[0]), "[0.375, -0.1875, 0.75]", "Bip01 at 0.75");
            eq(Arrays.toString(b.pos[1]), "[0.125, 0.0, 0.0]", "forearm at 0.25");
        });
        test("proportions: a bone without its own factor uses the default", () -> {
            FakeBones b = skeleton();
            child().shrink(b);
            eq(Arrays.toString(b.pos[2]), "[0.125, 0.0, 0.0625]", "head nub at the default 0.5");
        });
        test("proportions: restore puts back exactly what was there", () -> {
            FakeBones b = skeleton();
            String before = b.show();
            child().shrink(b).restore(b);
            eq(b.show(), before, "positions after restore");
        });
        test("proportions: shrinking frame after frame does not add up", () -> {
            // The game blends each frame with the last one's bones, so they
            // must be back to adult size between frames.
            FakeBones once = skeleton();
            child().shrink(once);
            FakeBones framed = skeleton();
            for (int frame = 0; frame < 3; frame++) child().shrink(framed).restore(framed);
            child().shrink(framed);
            eq(framed.show(), once.show(), "after four frames");
        });
        test("proportions: a factor of zero or less is refused, naming the bone", () -> {
            IllegalArgumentException e = fails(IllegalArgumentException.class,
                    () -> new Proportions(0.8f, Map.of("Bip01_Head", 0f)), "zero");
            check(e.getMessage().contains("Bip01_Head"), e.getMessage());
            fails(IllegalArgumentException.class, () -> new Proportions(-1f, Map.of()), "negative default");
        });
        test("proportions: reads the Lua config (numbers arrive as doubles)", () -> {
            Map<Object, Object> bones = new HashMap<>();
            bones.put("Bip01", 0.75);
            Map<Object, Object> cfg = new HashMap<>();
            cfg.put("default", 0.5);
            cfg.put("bones", bones);
            cfg.put("enabled", true); // other keys are Lua's business
            Proportions p = Proportions.fromConfig(cfg);
            eq(p.factor("Bip01"), 0.75f, "own factor");
            eq(p.factor("Bip01_Head"), 0.5f, "default");
        });
        test("proportions: a config without bones scales every bone by the default", () -> {
            eq(Proportions.fromConfig(Map.of("default", 0.5)).factor("Bip01"), 0.5f, "Bip01");
        });
        test("proportions: a config without a number for the default is refused", () -> {
            IllegalArgumentException e = fails(IllegalArgumentException.class,
                    () -> Proportions.fromConfig(Map.of("bones", Map.of())), "no default");
            check(e.getMessage().contains("default"), e.getMessage());
        });
        test("proportions: a bone factor that is not a number is refused, naming the bone", () -> {
            IllegalArgumentException e = fails(IllegalArgumentException.class,
                    () -> Proportions.fromConfig(Map.of("default", 0.8, "bones", Map.of("Bip01", "big"))), "string");
            check(e.getMessage().contains("Bip01"), e.getMessage());
        });
    }
}
