package childrenofapocalypse;

import java.lang.reflect.Method;
import java.util.Optional;
import java.util.concurrent.CopyOnWriteArrayList;
import se.krka.kahlua.integration.annotations.LuaMethod;
import zombie.ai.AIBrainPlayerControlVars;
import zombie.characters.IsoPlayer;
import zombie.characters.component.AIComponent;
import zombie.iso.fboRenderChunk.FBORenderCell;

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

    @LuaMethod(name = "coaNpcRegister", global = true)
    public static void register(IsoPlayer npc) {
        if (npc != null && !all.contains(npc)) all.add(npc); // npc can be nil from Lua
    }

    @LuaMethod(name = "coaNpcUnregister", global = true)
    public static void unregister(IsoPlayer npc) {
        all.remove(npc);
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
}
