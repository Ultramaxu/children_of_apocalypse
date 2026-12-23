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
 * Pure: the skeleton comes in through Bones (ChildBodies adapts the game's).
 */
public final class Proportions {
    /** A skeleton's bones, each with its scale. Bone 0 is the root, which carries all the others. */
    public interface Bones {
        int count();
        String name(int i);
        /** Copies bone i's scale into out[0..2]. */
        void scale(int i, float[] out);
        void setScale(int i, float x, float y, float z);
    }

    private record Original(int bone, float x, float y, float z) {}

    /** The adult scales that shrink() replaced. */
    public static final class Shrunk {
        private final List<Original> originals = new ArrayList<>();

        private Shrunk() {}

        /** The same skeleton shrink() was given, within the same update. */
        public void restore(Bones bones) {
            for (Original o : originals) bones.setScale(o.bone(), o.x(), o.y(), o.z());
        }
    }

    private final float size;
    private final Map<String, Float> byBone;

    /** size: the whole body next to an adult's. byBone: extra factors, by bone name. */
    public Proportions(float size, Map<String, Float> byBone) {
        requirePositive("size", size);
        byBone.forEach(Proportions::requirePositive);
        this.size = size;
        this.byBone = Map.copyOf(byBone);
    }

    private static void requirePositive(String what, float f) {
        if (!(f > 0)) throw new IllegalArgumentException("factor for " + what + " must be above 0, got " + f);
    }

    /**
     * From the Lua config (COA/domain/ChildBody.lua) as plain maps:
     * { size = 0.78, bones = { Bip01_Head = 1.15 } }. Lua numbers arrive as
     * doubles. Other keys are ignored.
     */
    public static Proportions fromConfig(Map<?, ?> config) {
        Map<String, Float> byBone = new HashMap<>();
        if (config.get("bones") instanceof Map<?, ?> bones) {
            bones.forEach((bone, f) -> byBone.put(String.valueOf(bone), number(f, String.valueOf(bone))));
        }
        return new Proportions(number(config.get("size"), "size"), byBone);
    }

    private static float number(Object value, String what) {
        if (value instanceof Number n) return n.floatValue();
        throw new IllegalArgumentException("factor for " + what + " must be a number, got " + value);
    }

    private float factor(int i, String bone) {
        return byBone.getOrDefault(bone, 1f) * (i == 0 ? size : 1f);
    }

    /** Scales the root and the named bones; restore the result after use. */
    public Shrunk shrink(Bones bones) {
        Shrunk shrunk = new Shrunk();
        float[] s = new float[3];
        for (int i = 0; i < bones.count(); i++) {
            float f = factor(i, bones.name(i));
            if (f == 1f) continue;
            bones.scale(i, s);
            shrunk.originals.add(new Original(i, s[0], s[1], s[2]));
            bones.setScale(i, s[0] * f, s[1] * f, s[2] * f);
        }
        return shrunk;
    }
}
