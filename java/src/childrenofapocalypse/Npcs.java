package childrenofapocalypse;

import java.lang.reflect.Method;
import java.util.concurrent.CopyOnWriteArrayList;
import se.krka.kahlua.integration.annotations.LuaMethod;
import zombie.ai.AIBrainPlayerControlVars;
import zombie.characters.IsoPlayer;
import zombie.characters.component.AIComponent;

/**
 * Our NPC bodies (IsoPlayer with setNpc(true)), and what the vanilla engine
 * needs to treat them as real characters. In single player B42 only draws the
 * players in IsoPlayer.players, so we draw ours right after them.
 *
 * Methods called from patches are public: patch code is inlined into game
 * classes in other packages.
 */
public class Npcs {
    static final CopyOnWriteArrayList<IsoPlayer> all = new CopyOnWriteArrayList<>();
    private static Method renderPlayer;
    private static boolean renderFailed;

    @LuaMethod(name = "coaNpcRegister", global = true)
    public static void register(IsoPlayer npc) {
        if (npc != null && !all.contains(npc)) all.add(npc);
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

    /** Vanilla's AI input for NPCs. Null if the NPC has no AIComponent. */
    public static AIBrainPlayerControlVars controls(IsoPlayer npc) {
        AIComponent ai = npc.getECSComponent(AIComponent.class);
        return ai == null ? null : ai.getHumanControlVars();
    }

    @LuaMethod(name = "coaNpcHasAI", global = true)
    public static boolean hasAI(IsoPlayer npc) {
        return controls(npc) != null;
    }

    /** Tell the NPC's animation it is moving (vanilla AIComponent justMoved). */
    @LuaMethod(name = "coaNpcSetMoving", global = true)
    public static boolean setMoving(IsoPlayer npc, boolean moving) {
        AIBrainPlayerControlVars c = controls(npc);
        if (c == null) return false;
        c.justMoved = moving;
        return true;
    }

    @LuaMethod(name = "coaNpcSetRunning", global = true)
    public static boolean setRunning(IsoPlayer npc, boolean running) {
        AIBrainPlayerControlVars c = controls(npc);
        if (c == null) return false;
        c.running = running;
        return true;
    }

    /** Called after FBORenderCell.renderPlayers(playerIndex). */
    public static void renderAfterPlayers(Object fboRenderCell, int playerIndex) {
        if (all.isEmpty() || renderFailed) return;
        try {
            if (renderPlayer == null) {
                renderPlayer = fboRenderCell.getClass()
                        .getDeclaredMethod("renderPlayer", int.class, IsoPlayer.class);
                renderPlayer.setAccessible(true);
            }
            for (IsoPlayer npc : all) {
                renderPlayer.invoke(fboRenderCell, playerIndex, npc);
            }
        } catch (Throwable t) {
            renderFailed = true; // log once, then stop trying every frame
            System.out.println("[COA-Java] NPC render failed, disabled: " + t);
            t.printStackTrace(System.out);
        }
    }
}
