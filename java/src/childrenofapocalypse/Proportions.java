package childrenofapocalypse;

import java.util.HashMap;
import java.util.Map;

/**
 * A child's proportions: how long each bone is next to an adult's. The game's
 * human animations key every bone's offset from its parent (its position),
 * so a bone's length comes from the animation. Scaling those offsets just
 * before the bones are chained into the skeleton draws a shorter body with
 * every animation, vanilla or modded, without copies of them (docs: the
 * Phase 6 findings in the progress doc).
 *
 * The scaled offsets must not stay: the next frame blends with this frame's
 * bones, so they would shrink again. shrink() returns what restore() needs
 * to put them back once the skeleton is built.
 *
 * Pure: the skeleton comes in through Bones (ChildBodies adapts the game's).
 */
public final class Proportions {
    /** A skeleton's bones, each with its offset from its parent. */
    public interface Bones {
        int count();
        String name(int i);
        /** Copies bone i's offset into out[0..2]. */
        void position(int i, float[] out);
        void setPosition(int i, float x, float y, float z);
    }

    /** The adult offsets that shrink() replaced. */
    public static final class Shrunk {
        private final float[] original;

        private Shrunk(float[] original) {
            this.original = original;
        }

        /** The same skeleton shrink() was given, within the same update. */
        public void restore(Bones bones) {
            int n = original.length / 3;
            for (int i = 0; i < n; i++) {
                bones.setPosition(i, original[i * 3], original[i * 3 + 1], original[i * 3 + 2]);
            }
        }
    }

    private final float fallback;
    private final Map<String, Float> byBone;

    /** fallback: the factor of every bone not in byBone. */
    public Proportions(float fallback, Map<String, Float> byBone) {
        requirePositive("default", fallback);
        byBone.forEach((bone, f) -> requirePositive(bone, f));
        this.fallback = fallback;
        this.byBone = Map.copyOf(byBone);
    }

    private static void requirePositive(String what, float f) {
        if (!(f > 0)) throw new IllegalArgumentException("factor for " + what + " must be above 0, got " + f);
    }

    /**
     * From the Lua config (COA/domain/ChildBody.lua) as plain maps:
     * { default = 0.8, bones = { Bip01 = 0.79, ... } }. Lua numbers arrive as
     * doubles. Other keys are ignored.
     */
    public static Proportions fromConfig(Map<?, ?> config) {
        float fallback = number(config.get("default"), "default");
        Map<String, Float> byBone = new HashMap<>();
        if (config.get("bones") instanceof Map<?, ?> bones) {
            bones.forEach((bone, f) -> byBone.put(String.valueOf(bone), number(f, String.valueOf(bone))));
        }
        return new Proportions(fallback, byBone);
    }

    private static float number(Object value, String what) {
        if (value instanceof Number n) return n.floatValue();
        throw new IllegalArgumentException("factor for " + what + " must be a number, got " + value);
    }

    public float factor(String bone) {
        return byBone.getOrDefault(bone, fallback);
    }

    /** Scales every bone's offset by its factor; restore the result after use. */
    public Shrunk shrink(Bones bones) {
        int n = bones.count();
        float[] original = new float[n * 3];
        float[] p = new float[3];
        for (int i = 0; i < n; i++) {
            bones.position(i, p);
            System.arraycopy(p, 0, original, i * 3, 3);
            float f = factor(bones.name(i));
            bones.setPosition(i, p[0] * f, p[1] * f, p[2] * f);
        }
        return new Shrunk(original);
    }
}
