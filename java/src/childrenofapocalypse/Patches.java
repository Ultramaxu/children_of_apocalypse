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
    /** Each distinct error is logged once (see LogOnce), not every frame. */
    public static void adviceError(String where, Throwable t) {
        LogOnce.error("patch " + where, t);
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

    /**
     * IsoPlayer.updateLOS sets every moving object's alpha for viewer
     * playerIndex from this player's line of sight. Our NPCs have playerIndex
     * 0, the real player's, so they hid the player (and showed or hid
     * zombies) by what the NPC could see. NPCs skip it and run
     * Npcs.zombiesSpot instead, so zombies can still find them.
     */
    @Patch(className = "zombie.characters.IsoPlayer", methodName = "updateLOS")
    public static class NpcSkipsLOS {
        @Patch.OnEnter(skipOn = true)
        public static boolean enter(@Patch.This Object self) {
            try {
                if (!Npcs.isOurs(self)) return false;
                Npcs.zombiesSpot((zombie.characters.IsoPlayer) self);
                return true;
            } catch (Throwable t) {
                Patches.adviceError("NpcSkipsLOS", t);
                return false;
            }
        }
    }
}
