package childrenofapocalypse;

import java.util.ArrayList;
import java.util.HashMap;
import java.util.List;
import java.util.Map;

/**
 * A child's proportions: the whole body at a size, and some bones scaled on
 * top of that (a bigger head). A bone's scale carries everything attached to
 * it, so scaling the root shrinks the skeleton, the mesh, the clothes and
 * what is in the hands together, with every animation, vanilla or modded.
 *
 * The scale must not stay: the next frame blends with this frame's bones, so
 * they would shrink again. shrink() returns what restore() needs to put them
 * back once the skeleton is built.
 *
 * On furniture there is one thing more: the animations put an adult's hips at
 * the height of the seat, and shrinking brings them down with the rest, into
 * it. So the root goes up by what the seat's height lost, as he gets down on
 * it (his hips' height tells how far he is). His feet then dangle.
 *
 * Pure: the skeleton comes in through Bones (ChildBodies adapts the game's).
 */
public final class Proportions {
    /** What he sits or lies on. */
    public enum On { GROUND, SEAT, BED }

    /** The bone at the hips, which carries the body; its z is the height above the ground. */
    private static final String HIPS = "Bip01";
    /** That height in the game's animations: standing (Bob_Idle), and lying in a bed (Bob_Asleep). Sitting is lower. */
    private static final float HIPS_STANDING = 0.505f;
    private static final float HIPS_DOWN = 0.413f;

    /**
     * A skeleton's bones, each with its scale and its position in its parent.
     * Bone 0 is the root, which carries all the others: it stands on the
     * ground, y up.
     */
    public interface Bones {
        int count();
        String name(int i);
        /** Copies bone i's scale into out[0..2]. */
        void scale(int i, float[] out);
        void setScale(int i, float x, float y, float z);
        /** Copies bone i's position into out[0..2]. */
        void position(int i, float[] out);
        void setPosition(int i, float x, float y, float z);
    }

    private record Original(int bone, float x, float y, float z) {}

    /** The adult scales, and the root's place, that shrink() replaced. */
    public static final class Shrunk {
        private final List<Original> originals = new ArrayList<>();

        private final float[] root = new float[3];

        private Shrunk() {}

        /** The same skeleton shrink() was given, within the same update. */
        public void restore(Bones bones) {
            for (Original o : originals) bones.setScale(o.bone(), o.x(), o.y(), o.z());
            bones.setPosition(0, root[0], root[1], root[2]);
        }
    }

    private final float size;
    private final Map<String, Float> byBone;
    private final float seatHeight;
    private final float bedHeight;

    /**
     * size: the whole body next to an adult's. byBone: extra factors, by bone
     * name. The heights of a seat and a bed: in the skeleton's measure, where
     * an adult's hips are at 0.505.
     */
    public Proportions(float size, Map<String, Float> byBone, float seatHeight, float bedHeight) {
        requirePositive("size", size);
        byBone.forEach(Proportions::requirePositive);
        this.size = size;
        this.byBone = Map.copyOf(byBone);
        this.seatHeight = seatHeight;
        this.bedHeight = bedHeight;
    }

    private static void requirePositive(String what, float f) {
        if (!(f > 0)) throw new IllegalArgumentException("factor for " + what + " must be above 0, got " + f);
    }

    /**
     * From the Lua config (COA/domain/ChildBody.lua) as plain maps:
     * { size = 0.78, bones = { Bip01_Head = 1.15 }, seatHeight = 0.24,
     * bedHeight = 0.29 }. Lua numbers arrive as doubles. A height left out is
     * 0: no lift. Other keys are ignored.
     */
    public static Proportions fromConfig(Map<?, ?> config) {
        Map<String, Float> byBone = new HashMap<>();
        if (config.get("bones") instanceof Map<?, ?> bones) {
            bones.forEach((bone, f) -> byBone.put(String.valueOf(bone), number(f, String.valueOf(bone))));
        }
        return new Proportions(number(config.get("size"), "size"), byBone,
                height(config, "seatHeight"), height(config, "bedHeight"));
    }

    private static float height(Map<?, ?> config, String key) {
        return config.containsKey(key) ? number(config.get(key), key) : 0f;
    }

    private static float number(Object value, String what) {
        if (value instanceof Number n) return n.floatValue();
        throw new IllegalArgumentException("factor for " + what + " must be a number, got " + value);
    }

    private float factor(int i, String bone) {
        return byBone.getOrDefault(bone, 1f) * (i == 0 ? size : 1f);
    }

    /** How far down his hips are: 0 standing, 1 sitting or lying. */
    private static float down(Bones bones) {
        float[] p = new float[3];
        for (int i = 0; i < bones.count(); i++) {
            if (!HIPS.equals(bones.name(i))) continue;
            bones.position(i, p);
            return Math.clamp((HIPS_STANDING - p[2]) / (HIPS_STANDING - HIPS_DOWN), 0f, 1f);
        }
        return 0f;
    }

    private float lift(Bones bones, On on) {
        float height = switch (on) {
            case GROUND -> 0f;
            case SEAT -> seatHeight;
            case BED -> bedHeight;
        };
        return (1f - size) * height * down(bones);
    }

    /** Scales the root and the named bones, and lifts him onto what he is on; restore the result after use. */
    public Shrunk shrink(Bones bones, On on) {
        Shrunk shrunk = new Shrunk();
        float[] s = new float[3];
        for (int i = 0; i < bones.count(); i++) {
            float f = factor(i, bones.name(i));
            if (f == 1f) continue;
            bones.scale(i, s);
            shrunk.originals.add(new Original(i, s[0], s[1], s[2]));
            bones.setScale(i, s[0] * f, s[1] * f, s[2] * f);
        }
        float[] root = shrunk.root;
        bones.position(0, root);
        bones.setPosition(0, root[0], root[1] + lift(bones, on), root[2]);
        return shrunk;
    }
}
