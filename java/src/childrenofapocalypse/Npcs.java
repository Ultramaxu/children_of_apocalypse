package childrenofapocalypse;

import java.lang.reflect.Field;
import java.lang.reflect.Method;
import java.util.Optional;
import java.util.concurrent.CopyOnWriteArrayList;
import se.krka.kahlua.integration.annotations.LuaMethod;
import se.krka.kahlua.vm.KahluaTable;
import zombie.Lua.LuaManager;
import zombie.ai.AIBrainPlayerControlVars;
import zombie.characters.IsoPlayer;
import zombie.characters.IsoZombie;
import zombie.characters.component.AIComponent;
import zombie.iso.IsoCell;
import zombie.iso.IsoWorld;
import zombie.iso.fboRenderChunk.FBORenderCell;
import zombie.pathfind.Path;
import zombie.pathfind.PathFindBehavior2;
import zombie.pathfind.PathNode;

/**
 * Our NPC bodies (IsoPlayer with setNpc(true)), and what the vanilla engine
 * needs to treat them as real characters. In single player B42 only draws the
 * players in IsoPlayer.players, so we draw ours right after them.
 *
 * Methods called from patches are public: patch code is inlined into game
 * classes in other packages.
 *
 * No nulls of our own here. Values from Lua or the game that can be nil/null
 * are checked where they come in.
 */
public class Npcs {
    static final CopyOnWriteArrayList<IsoPlayer> all = new CopyOnWriteArrayList<>();
    /** The world the NPCs are in; the game makes a new one for each game it loads. */
    private static volatile Optional<IsoCell> world = Optional.empty();
    /** FBORenderCell.renderPlayer(int, IsoPlayer), private; empty if the game changed it. */
    private static final Optional<Method> renderPlayer = findRenderPlayer();
    private static volatile boolean renderFailed;

    private static Optional<Method> findRenderPlayer() {
        try {
            Method m = FBORenderCell.class.getDeclaredMethod("renderPlayer", int.class, IsoPlayer.class);
            m.setAccessible(true);
            return Optional.of(m);
        } catch (Throwable t) {
            LogOnce.error("finding FBORenderCell.renderPlayer (NPCs will be invisible)", t);
            return Optional.empty();
        }
    }

    /** PathFindBehavior2.path, private: the planned path. Empty if the game changed it. */
    private static final Optional<Field> pfbPath = DevTools.findField(PathFindBehavior2.class, "path");

    /**
     * The NPC's planned path, as a Lua list of { x, y, z } (empty when there
     * is none). Path is not exposed to Lua, so Java copies it out.
     */
    @LuaMethod(name = "coaNpcPath", global = true)
    public static KahluaTable path(IsoPlayer npc) {
        KahluaTable out = LuaManager.platform.newTable();
        if (npc == null || pfbPath.isEmpty()) return out; // npc can be nil from Lua
        try {
            Object value = pfbPath.get().get(npc.getPathFindBehavior2());
            if (!(value instanceof Path p)) return out;
            for (int i = 0; i < p.size(); i++) {
                PathNode n = p.getNode(i);
                KahluaTable t = LuaManager.platform.newTable();
                t.rawset("x", (double) n.x);
                t.rawset("y", (double) n.y);
                t.rawset("z", (double) n.z);
                out.rawset(i + 1, t);
            }
        } catch (Throwable t) {
            LogOnce.error("reading an NPC path", t);
        }
        return out;
    }

    @LuaMethod(name = "coaNpcRegister", global = true)
    public static void register(IsoPlayer npc) {
        if (npc == null) return; // npc can be nil from Lua
        world = Optional.of(IsoWorld.instance.getCell());
        if (!all.contains(npc)) all.add(npc);
    }

    /** Are the registered NPCs from a game played before this one? */
    static boolean fromAnotherGame() {
        return world.isPresent() && world.get() != IsoWorld.instance.getCell();
    }

    /**
     * Is he in the world? The game takes characters out of it with the area
     * they are in, once the player is far enough (IsoChunk.removeFromWorld).
     */
    @LuaMethod(name = "coaNpcInWorld", global = true)
    public static boolean inWorld(IsoPlayer npc) {
        IsoCell cell = IsoWorld.instance.getCell();
        return cell.getObjectList().contains(npc) || cell.getAddList().contains(npc); // addList: in it from the next frame
    }

    @LuaMethod(name = "coaNpcUnregister", global = true)
    public static void unregister(IsoPlayer npc) {
        all.remove(npc);
        ChildBodies.clear(npc);
    }

    /**
     * He is in no bed any more. The game forgets to say so when he is hit
     * while in one (PlayerOnBedState.exit, PlayerGetUpState.exit): he could
     * not turn or walk from then on.
     */
    @LuaMethod(name = "coaNpcOffBed", global = true)
    public static void offBed(IsoPlayer npc) {
        if (npc == null) return; // npc can be nil from Lua
        npc.setOnBed(false);
        npc.setSitOnFurnitureObject(null); // null: none, for the game
        npc.blockTurning = false;
        npc.setIgnoreMovement(false);
        npc.setCollidable(true);
    }

    @LuaMethod(name = "coaNpcCount", global = true)
    public static int count() {
        return all.size();
    }

    public static boolean isOurs(Object o) {
        return o instanceof IsoPlayer && all.contains(o);
    }

    /** Vanilla's AI input for NPCs; empty if the NPC has no AIComponent. */
    public static Optional<AIBrainPlayerControlVars> controls(IsoPlayer npc) {
        // getECSComponent returns null when the component is missing.
        return Optional.ofNullable(npc.getECSComponent(AIComponent.class))
                .map(AIComponent::getHumanControlVars);
    }

    @LuaMethod(name = "coaNpcHasAI", global = true)
    public static boolean hasAI(IsoPlayer npc) {
        return controls(npc).isPresent();
    }

    /** Tell the NPC's animation it is moving (vanilla AIComponent justMoved). */
    @LuaMethod(name = "coaNpcSetMoving", global = true)
    public static boolean setMoving(IsoPlayer npc, boolean moving) {
        controls(npc).ifPresent(c -> c.justMoved = moving);
        return hasAI(npc);
    }

    /** Run instead of walk (vanilla AIComponent running). */
    @LuaMethod(name = "coaNpcSetRunning", global = true)
    public static boolean setRunning(IsoPlayer npc, boolean running) {
        controls(npc).ifPresent(c -> c.running = running);
        return hasAI(npc);
    }

    /** Called after FBORenderCell.renderPlayers(playerIndex). */
    public static void renderAfterPlayers(Object fboRenderCell, int playerIndex) {
        if (all.isEmpty() || renderFailed || renderPlayer.isEmpty()) return;
        try {
            for (IsoPlayer npc : all) {
                renderPlayer.get().invoke(fboRenderCell, playerIndex, npc);
            }
        } catch (Throwable t) {
            renderFailed = true; // stop trying every frame
            LogOnce.error("NPC render (disabled)", t);
        }
    }

    /** Zombies farther than this never get to spot an NPC (their view distance is shorter). */
    private static final float SPOT_RANGE = 40f;

    /**
     * Our replacement for IsoPlayer.updateLOS on NPCs: only the part where
     * nearby zombies get a chance to spot the character. Vanilla gates that on
     * the grid's could-see data for playerIndex, which is the real player's
     * view, so we test the zombie's line of sight to the NPC instead.
     * IsoZombie.spotted (via TestZombieSpotPlayer) still applies the zombie's
     * own rules: sight range, light, sneaking, chance.
     */
    public static void zombiesSpot(IsoPlayer npc) {
        if (npc.isDead() || npc.isAsleep() || npc.getCurrentSquare() == null) return; // square: null when not in the world
        float detection = npc.getDetectionRange();
        for (IsoZombie zombie : npc.getCell().getZombieList()) {
            if (zombie.isDead() || Math.abs(zombie.getZ() - npc.getZ()) >= 1f) continue;
            float dist = zombie.DistTo(npc);
            if (dist > SPOT_RANGE) continue;
            if (dist < detection || zombie.CanSee(npc)) npc.TestZombieSpotPlayer(zombie);
        }
    }
}
