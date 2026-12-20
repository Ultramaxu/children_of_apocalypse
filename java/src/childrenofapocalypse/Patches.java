package childrenofapocalypse;

import me.zed_0xff.zombie_buddy.Patch;

/**
 * Patches to vanilla classes. Keep each one small and say why it exists.
 *
 * ZombieBuddy inlines the advice code into the patched game class, so
 * everything an advice method touches here must be public. Wrap advice bodies
 * in try/catch: an exception there breaks the game method it sits in.
 */
public class Patches {
    /** Set when an advice failed, so it is logged once, not every frame. */
    public static volatile boolean adviceFailed = false;

    public static void adviceError(String where, Throwable t) {
        if (adviceFailed) return;
        adviceFailed = true;
        System.out.println("[COA-Java] patch " + where + " failed: " + t);
        t.printStackTrace(System.out);
    }

    /** Set once the first IsoPlayer.update() has run through our patch. */
    public static volatile boolean playerUpdateSeen = false;

    @Patch(className = "zombie.characters.IsoPlayer", methodName = "update")
    public static class PlayerUpdate {
        @Patch.OnEnter
        public static void enter(@Patch.This Object self) {
            if (!playerUpdateSeen) {
                playerUpdateSeen = true;
                System.out.println("[COA-Java] IsoPlayer.update patched, first call on " + self);
            }
        }
    }

    /** B42 single player draws only IsoPlayer.players; draw our NPCs too. */
    @Patch(className = "zombie.iso.fboRenderChunk.FBORenderCell", methodName = "renderPlayers")
    public static class RenderNpcs {
        @Patch.OnExit
        public static void exit(@Patch.This Object self, @Patch.Argument(0) int playerIndex) {
            try {
                Npcs.renderAfterPlayers(self, playerIndex);
            } catch (Throwable t) {
                Patches.adviceError("RenderNpcs", t);
            }
        }
    }
}
