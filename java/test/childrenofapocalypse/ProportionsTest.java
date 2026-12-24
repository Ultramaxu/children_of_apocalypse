package childrenofapocalypse;

import static childrenofapocalypse.TestMain.*;

import java.util.Arrays;
import java.util.HashMap;
import java.util.Map;

/** A child's proportions: bones scaled for drawing, then put back. */
class ProportionsTest {
    /** A skeleton in memory, standing: bone names (the root first), their scales and positions. */
    static final class FakeBones implements Proportions.Bones {
        final String[] names = { "Dummy01", "Bip01", "Bip01_Head" };
        final float[][] scale = { { 1f, 1f, 1f }, { 1f, 1f, 1f }, { 1f, 2f, 4f } };
        final float[][] position = { { 1f, 2f, 3f }, { 0f, 0f, STANDING }, { 0f, 0f, 0.1f } };
        int writes = 0;

        public int count() { return names.length; }
        public String name(int i) { return names[i]; }
        public void scale(int i, float[] out) { System.arraycopy(scale[i], 0, out, 0, 3); }
        public void setScale(int i, float x, float y, float z) {
            scale[i] = new float[] { x, y, z };
            writes++;
        }

        public void position(int i, float[] out) { System.arraycopy(position[i], 0, out, 0, 3); }
        public void setPosition(int i, float x, float y, float z) { position[i] = new float[] { x, y, z }; }

        /** With the hips that far down from standing, 1 being as low as lying in a bed. */
        FakeBones down(float part) {
            position[1][2] = STANDING - part * (STANDING - 0.413f);
            return this;
        }

        String show() { return Arrays.deepToString(scale); }
        String where() { return Arrays.deepToString(position); }
    }

    private static final float STANDING = 0.505f;

    /** How far shrinking a body of half an adult's size lifts it. */
    private static float lift(FakeBones b, Proportions.On on) {
        new Proportions(0.5f, Map.of(), 0.25f, 0.5f).shrink(b, on);
        return b.position[0][1] - 2f;
    }

    private static void near(float got, double want, String what) {
        check(Math.abs(got - want) < 1e-5, what + ": expected " + want + ", got " + got);
    }

    static Proportions child() {
        return new Proportions(0.75f, Map.of("Bip01_Head", 1.25f), 0f, 0f);
    }

    static void register() {
        test("proportions: the size scales the root, which carries the whole body", () -> {
            FakeBones b = new FakeBones();
            child().shrink(b, Proportions.On.GROUND);
            eq(Arrays.toString(b.scale[0]), "[0.75, 0.75, 0.75]", "root");
        });
        test("proportions: a named bone is scaled by its own factor, on top of the animation's scale", () -> {
            FakeBones b = new FakeBones();
            child().shrink(b, Proportions.On.GROUND);
            eq(Arrays.toString(b.scale[2]), "[1.25, 2.5, 5.0]", "head");
        });
        test("proportions: a root named in bones gets both factors", () -> {
            FakeBones b = new FakeBones();
            new Proportions(0.5f, Map.of("Dummy01", 0.5f), 0f, 0f).shrink(b, Proportions.On.GROUND);
            eq(Arrays.toString(b.scale[0]), "[0.25, 0.25, 0.25]", "root");
        });
        test("proportions: other bones are not written at all", () -> {
            FakeBones b = new FakeBones();
            Proportions.Shrunk s = child().shrink(b, Proportions.On.GROUND);
            eq(Arrays.toString(b.scale[1]), "[1.0, 1.0, 1.0]", "Bip01");
            eq(b.writes, 2, "root and head only");
            s.restore(b);
            eq(b.writes, 4, "and only those are put back");
        });
        test("proportions: restore puts back exactly what was there", () -> {
            FakeBones b = new FakeBones();
            String before = b.show();
            child().shrink(b, Proportions.On.GROUND).restore(b);
            eq(b.show(), before, "scales after restore");
        });
        test("proportions: shrinking frame after frame does not add up", () -> {
            // The game blends each frame with the last one's bones, so they
            // must be back to adult size between frames.
            FakeBones once = new FakeBones();
            child().shrink(once, Proportions.On.GROUND);
            FakeBones framed = new FakeBones();
            for (int frame = 0; frame < 3; frame++) child().shrink(framed, Proportions.On.GROUND).restore(framed);
            child().shrink(framed, Proportions.On.GROUND);
            eq(framed.show(), once.show(), "after four frames");
        });
        test("proportions: a factor of zero or less is refused, naming what", () -> {
            IllegalArgumentException e = fails(IllegalArgumentException.class,
                    () -> new Proportions(0.8f, Map.of("Bip01_Head", 0f), 0f, 0f), "zero");
            check(e.getMessage().contains("Bip01_Head"), e.getMessage());
            e = fails(IllegalArgumentException.class, () -> new Proportions(-1f, Map.of(), 0f, 0f), "negative size");
            check(e.getMessage().contains("size"), e.getMessage());
        });
        test("proportions: reads the Lua config (numbers arrive as doubles)", () -> {
            Map<Object, Object> cfg = new HashMap<>();
            cfg.put("size", 0.75);
            cfg.put("bones", Map.of("Bip01_Head", 1.25));
            cfg.put("enabled", true); // other keys are Lua's business
            FakeBones read = new FakeBones();
            Proportions.fromConfig(cfg).shrink(read, Proportions.On.GROUND);
            FakeBones built = new FakeBones();
            child().shrink(built, Proportions.On.GROUND);
            eq(read.show(), built.show(), "same as built by hand");
        });
        test("proportions: a config without bones only sets the size", () -> {
            FakeBones b = new FakeBones();
            Proportions.fromConfig(Map.of("size", 0.5)).shrink(b, Proportions.On.GROUND);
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
        test("proportions: down on a seat or in a bed, he is lifted by what shrinking took from its height", () -> {
            near(lift(new FakeBones().down(1f), Proportions.On.SEAT), 0.125, "seat");
            near(lift(new FakeBones().down(1f), Proportions.On.BED), 0.25, "bed");
            near(lift(new FakeBones().down(1f), Proportions.On.GROUND), 0, "ground");
        });
        test("proportions: the lift comes with his hips going down, and no further", () -> {
            near(lift(new FakeBones(), Proportions.On.BED), 0, "still standing");
            near(lift(new FakeBones().down(0.5f), Proportions.On.BED), 0.125, "halfway");
            near(lift(new FakeBones().down(2f), Proportions.On.BED), 0.25, "lower");
            near(lift(new FakeBones().down(-1f), Proportions.On.BED), 0, "on his toes");
        });
        test("proportions: only the root is moved, only up, and put back", () -> {
            FakeBones b = new FakeBones().down(1f);
            String before = b.where();
            Proportions.Shrunk s = new Proportions(0.5f, Map.of(), 0.25f, 0.5f).shrink(b, Proportions.On.SEAT);
            eq(Arrays.toString(b.position[0]), "[1.0, 2.125, 3.0]", "root");
            check(Math.abs(b.position[1][2] - 0.413f) < 1e-5, "the hips are the root's to carry");
            s.restore(b);
            eq(b.where(), before, "positions after restore");
        });
        test("proportions: a skeleton without hips is not lifted", () -> {
            FakeBones b = new FakeBones().down(1f);
            b.names[1] = "Bone";
            near(lift(b, Proportions.On.BED), 0, "lift");
        });
        test("proportions: the heights come from the Lua config; without them, no lift", () -> {
            FakeBones b = new FakeBones().down(1f);
            Proportions.fromConfig(Map.of("size", 0.5, "seatHeight", 0.25, "bedHeight", 0.5)).shrink(b, Proportions.On.SEAT);
            near(b.position[0][1], 2.125, "seat");
            b = new FakeBones().down(1f);
            Proportions.fromConfig(Map.of("size", 0.5, "seatHeight", 0.25, "bedHeight", 0.5)).shrink(b, Proportions.On.BED);
            near(b.position[0][1], 2.25, "bed");
            b = new FakeBones().down(1f);
            Proportions.fromConfig(Map.of("size", 0.5)).shrink(b, Proportions.On.BED);
            near(b.position[0][1], 2, "none");
        });
        test("proportions: a height that is not a number is refused, naming it", () -> {
            IllegalArgumentException e = fails(IllegalArgumentException.class,
                    () -> Proportions.fromConfig(Map.of("size", 0.5, "bedHeight", "high")), "string");
            check(e.getMessage().contains("bedHeight"), e.getMessage());
        });
    }
}
