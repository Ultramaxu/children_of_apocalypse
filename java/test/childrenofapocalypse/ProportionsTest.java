package childrenofapocalypse;

import static childrenofapocalypse.TestMain.*;

import java.util.Arrays;
import java.util.HashMap;
import java.util.Map;

/** A child's proportions: bones scaled for drawing, then put back. */
class ProportionsTest {
    /** A skeleton in memory: bone names (the root first) and their scales. */
    static final class FakeBones implements Proportions.Bones {
        final String[] names = { "Dummy01", "Bip01", "Bip01_Head" };
        final float[][] scale = { { 1f, 1f, 1f }, { 1f, 1f, 1f }, { 1f, 2f, 4f } };
        int writes = 0;

        public int count() { return names.length; }
        public String name(int i) { return names[i]; }
        public void scale(int i, float[] out) { System.arraycopy(scale[i], 0, out, 0, 3); }
        public void setScale(int i, float x, float y, float z) {
            scale[i] = new float[] { x, y, z };
            writes++;
        }

        String show() { return Arrays.deepToString(scale); }
    }

    static Proportions child() {
        return new Proportions(0.75f, Map.of("Bip01_Head", 1.25f));
    }

    static void register() {
        test("proportions: the size scales the root, which carries the whole body", () -> {
            FakeBones b = new FakeBones();
            child().shrink(b);
            eq(Arrays.toString(b.scale[0]), "[0.75, 0.75, 0.75]", "root");
        });
        test("proportions: a named bone is scaled by its own factor, on top of the animation's scale", () -> {
            FakeBones b = new FakeBones();
            child().shrink(b);
            eq(Arrays.toString(b.scale[2]), "[1.25, 2.5, 5.0]", "head");
        });
        test("proportions: a root named in bones gets both factors", () -> {
            FakeBones b = new FakeBones();
            new Proportions(0.5f, Map.of("Dummy01", 0.5f)).shrink(b);
            eq(Arrays.toString(b.scale[0]), "[0.25, 0.25, 0.25]", "root");
        });
        test("proportions: other bones are not written at all", () -> {
            FakeBones b = new FakeBones();
            Proportions.Shrunk s = child().shrink(b);
            eq(Arrays.toString(b.scale[1]), "[1.0, 1.0, 1.0]", "Bip01");
            eq(b.writes, 2, "root and head only");
            s.restore(b);
            eq(b.writes, 4, "and only those are put back");
        });
        test("proportions: restore puts back exactly what was there", () -> {
            FakeBones b = new FakeBones();
            String before = b.show();
            child().shrink(b).restore(b);
            eq(b.show(), before, "scales after restore");
        });
        test("proportions: shrinking frame after frame does not add up", () -> {
            // The game blends each frame with the last one's bones, so they
            // must be back to adult size between frames.
            FakeBones once = new FakeBones();
            child().shrink(once);
            FakeBones framed = new FakeBones();
            for (int frame = 0; frame < 3; frame++) child().shrink(framed).restore(framed);
            child().shrink(framed);
            eq(framed.show(), once.show(), "after four frames");
        });
        test("proportions: a factor of zero or less is refused, naming what", () -> {
            IllegalArgumentException e = fails(IllegalArgumentException.class,
                    () -> new Proportions(0.8f, Map.of("Bip01_Head", 0f)), "zero");
            check(e.getMessage().contains("Bip01_Head"), e.getMessage());
            e = fails(IllegalArgumentException.class, () -> new Proportions(-1f, Map.of()), "negative size");
            check(e.getMessage().contains("size"), e.getMessage());
        });
        test("proportions: reads the Lua config (numbers arrive as doubles)", () -> {
            Map<Object, Object> cfg = new HashMap<>();
            cfg.put("size", 0.75);
            cfg.put("bones", Map.of("Bip01_Head", 1.25));
            cfg.put("enabled", true); // other keys are Lua's business
            FakeBones read = new FakeBones();
            Proportions.fromConfig(cfg).shrink(read);
            FakeBones built = new FakeBones();
            child().shrink(built);
            eq(read.show(), built.show(), "same as built by hand");
        });
        test("proportions: a config without bones only sets the size", () -> {
            FakeBones b = new FakeBones();
            Proportions.fromConfig(Map.of("size", 0.5)).shrink(b);
            eq(b.show(), "[[0.5, 0.5, 0.5], [1.0, 1.0, 1.0], [1.0, 2.0, 4.0]]", "scales");
        });
        test("proportions: a config without a number for the size is refused", () -> {
            IllegalArgumentException e = fails(IllegalArgumentException.class,
                    () -> Proportions.fromConfig(Map.of("bones", Map.of())), "no size");
            check(e.getMessage().contains("size"), e.getMessage());
        });
        test("proportions: a bone factor that is not a number is refused, naming the bone", () -> {
            IllegalArgumentException e = fails(IllegalArgumentException.class,
                    () -> Proportions.fromConfig(Map.of("size", 0.8, "bones", Map.of("Bip01", "big"))), "string");
            check(e.getMessage().contains("Bip01"), e.getMessage());
        });
    }
}
