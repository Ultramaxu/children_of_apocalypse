package childrenofapocalypse;

import java.util.HashMap;
import java.util.Map;
import java.util.Optional;
import java.util.concurrent.ConcurrentHashMap;
import org.lwjgl.util.vector.Quaternion;
import org.lwjgl.util.vector.Vector3f;
import se.krka.kahlua.integration.annotations.LuaMethod;
import se.krka.kahlua.vm.KahluaTable;
import se.krka.kahlua.vm.KahluaTableIterator;
import zombie.characters.IsoGameCharacter;
import zombie.characters.IsoPlayer;
import zombie.core.skinnedmodel.animation.AnimationPlayer;
import zombie.core.skinnedmodel.animation.BoneTransform;
import zombie.core.skinnedmodel.model.SkinningData;

/**
 * Which of our NPCs are drawn with a child's proportions (Proportions), and
 * the game's side of it: the AnimationPlayer's bones as Proportions.Bones,
 * and the helpers Patches.ChildProportions calls around
 * AnimationPlayer.updateModelTransforms.
 *
 * Clothes, hair and the body share the character's AnimationPlayer, so they
 * all follow the shorter bones. Each mesh is skinned against its own rest
 * pose, though, so an adult-shaped mesh keeps adult-sized pieces.
 *
 * Methods called from patches are public: patch code is inlined into game
 * classes in other packages.
 */
public final class ChildBodies {
    private static final Map<IsoGameCharacter, Proportions> proportions = new ConcurrentHashMap<>();

    public ChildBodies() {} // for exposeGlobalFunctions

    /**
     * Draw this NPC with the proportions in config, the table in
     * COA/domain/ChildBody.lua. Returns false (and logs why) if the config
     * is refused.
     */
    @LuaMethod(name = "coaNpcSetProportions", global = true)
    public static boolean set(IsoPlayer npc, KahluaTable config) {
        if (npc == null || config == null) return false; // either can be nil from Lua
        try {
            proportions.put(npc, Proportions.fromConfig(toMap(config)));
            return true;
        } catch (IllegalArgumentException e) {
            System.out.println("[COA-Java] child proportions refused: " + e.getMessage());
            return false;
        }
    }

    /** Draw this NPC at adult proportions again. */
    @LuaMethod(name = "coaNpcClearProportions", global = true)
    public static void clear(IsoPlayer npc) {
        if (npc != null) proportions.remove(npc); // npc can be nil from Lua
    }

    /** A Lua table as a map, nested tables included. */
    private static Map<Object, Object> toMap(KahluaTable t) {
        Map<Object, Object> out = new HashMap<>();
        KahluaTableIterator it = t.iterator();
        while (it.advance()) {
            Object v = it.getValue();
            out.put(it.getKey(), v instanceof KahluaTable nested ? toMap(nested) : v);
        }
        return out;
    }

    /**
     * On entering updateModelTransforms: shrinks the bones of an NPC with
     * proportions. Empty when this player is not one of them (most calls).
     */
    public static Optional<Proportions.Shrunk> shrink(Object animationPlayer) {
        if (proportions.isEmpty() || !(animationPlayer instanceof AnimationPlayer player)) return Optional.empty();
        // getIsoGameCharacter is null for players not bound to a character (props, UI models).
        IsoGameCharacter character = player.getIsoGameCharacter();
        if (character == null || !player.isReady() || !player.hasSkinningData()) return Optional.empty();
        return Optional.ofNullable(proportions.get(character)).map(p -> p.shrink(new PlayerBones(player)));
    }

    /** On leaving updateModelTransforms: the adult offsets back, for the next frame's blend. */
    public static void restore(Object animationPlayer, Optional<Proportions.Shrunk> shrunk) {
        if (shrunk.isPresent() && animationPlayer instanceof AnimationPlayer player) {
            shrunk.get().restore(new PlayerBones(player));
        }
    }

    /** An AnimationPlayer's local bone transforms, as Proportions sees them. */
    static final class PlayerBones implements Proportions.Bones {
        private final AnimationPlayer player;
        private final SkinningData skinning;
        private final Vector3f pos = new Vector3f();
        private final Quaternion rot = new Quaternion();
        private final Vector3f scale = new Vector3f();

        PlayerBones(AnimationPlayer player) {
            this.player = player;
            this.skinning = player.getSkinningData();
        }

        @Override public int count() {
            return Math.min(player.getNumBones(), skinning.numBones());
        }

        @Override public String name(int i) {
            return skinning.getBoneAt(i).name;
        }

        @Override public void position(int i, float[] out) {
            player.getBoneTransformAt(i).getPRS(pos, rot, scale);
            out[0] = pos.x;
            out[1] = pos.y;
            out[2] = pos.z;
        }

        /**
         * Through set(pos, rot, scale): BoneTransform.setPosition leaves the
         * cached matrix as it was, and updateModelTransforms reads the matrix.
         */
        @Override public void setPosition(int i, float x, float y, float z) {
            BoneTransform t = player.getBoneTransformAt(i);
            t.getPRS(pos, rot, scale);
            pos.set(x, y, z);
            t.set(pos, rot, scale);
        }
    }
}
