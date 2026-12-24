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

    /**
     * A child's proportions (ChildBodies, Proportions): the bones are scaled
     * just before updateModelTransforms chains them into the skeleton, and
     * put back after, because the next frame blends with them.
     * The skin transforms (UpdateSkinTransforms) come after and use the
     * shrunk skeleton.
     */
    @Patch(className = "zombie.core.skinnedmodel.animation.AnimationPlayer", methodName = "updateModelTransforms")
    public static class ChildProportions {
        @Patch.OnEnter
        public static void enter(@Patch.This Object self,
                @Patch.Local("coaShrunk") java.util.Optional<Proportions.Shrunk> shrunk) {
            try {
                shrunk = ChildBodies.shrink(self);
            } catch (Throwable t) {
                shrunk = java.util.Optional.empty();
                Patches.adviceError("ChildProportions enter", t);
            }
        }

        @Patch.OnExit(onThrowable = Throwable.class)
        public static void exit(@Patch.This Object self,
                @Patch.Local("coaShrunk") java.util.Optional<Proportions.Shrunk> shrunk) {
            try {
                // ByteBuddy starts the local as null; enter always sets it, so this is only a guard.
                if (shrunk != null) ChildBodies.restore(self, shrunk);
            } catch (Throwable t) {
                Patches.adviceError("ChildProportions exit", t);
            }
        }
    }

    /** A body mesh of our own (BodyMeshes) for the NPCs that were given one. */
    @Patch(className = "zombie.core.skinnedmodel.ModelManager", methodName = "getBodyModel")
    public static class OwnBodyMesh {
        @Patch.OnExit
        public static void exit(@Patch.Argument(0) zombie.characters.IsoGameCharacter character,
                @Patch.Return(readOnly = false) zombie.core.skinnedmodel.model.Model model) {
            try {
                model = BodyMeshes.of(character).orElse(model);
            } catch (Throwable t) {
                Patches.adviceError("OwnBodyMesh", t);
            }
        }
    }

    /**
     * "Look at this" (LookCapture): the frame's UI starts here, so the world
     * is drawn. Read what the player pointed at now, without the UI on it.
     * TO VERIFY in Build 42: that StartFrameUI comes after the world is on
     * the screen, and before any UI is.
     */
    @Patch(className = "zombie.core.Core", methodName = "StartFrameUI")
    public static class LookBeforeUI {
        @Patch.OnEnter
        public static void enter() {
            try {
                LookCapture.beforeUI();
            } catch (Throwable t) {
                Patches.adviceError("LookBeforeUI", t);
            }
        }
    }

    /** Beards (and hair) grow over time on local players; our children's do not. */
    @Patch(className = "zombie.characters.IsoGameCharacter", methodName = "updateBeardAndHair")
    public static class NoBeardGrowth {
        @Patch.OnEnter(skipOn = true)
        public static boolean enter(@Patch.This Object self) {
            return Patches.skipForNpc(self, "NoBeardGrowth");
        }
    }

    /*
     * Input handlers that IsoPlayer.updateInternal2 calls without an isNpc()
     * check. They read the keyboard, mouse or gamepad of "player 0", which is
     * also our NPCs' playerIndex: the NPC crouched when the player did. NPCs
     * skip them. (UpdateInputState, the main input read, is already skipped
     * for NPCs by vanilla.)
     */

    /** True when the advice should skip the method: self is one of our NPCs. */
    public static boolean skipForNpc(Object self, String where) {
        try {
            return Npcs.isOurs(self);
        } catch (Throwable t) {
            adviceError(where, t);
            return false;
        }
    }

    /** NPCs ignore the crouch toggle (updateSneakKey). */
    @Patch(className = "zombie.characters.IsoPlayer", methodName = "updateSneakKey")
    public static class SkipSneakKey {
        @Patch.OnEnter(skipOn = true)
        public static boolean enter(@Patch.This Object self) {
            return Patches.skipForNpc(self, "SkipSneakKey");
        }
    }

    /** NPCs ignore the interact key (updateUseKey). */
    @Patch(className = "zombie.characters.IsoPlayer", methodName = "updateUseKey")
    public static class SkipUseKey {
        @Patch.OnEnter(skipOn = true)
        public static boolean enter(@Patch.This Object self) {
            return Patches.skipForNpc(self, "SkipUseKey");
        }
    }

    /** NPCs ignore a debug key (updateGodModeKey). */
    @Patch(className = "zombie.characters.IsoPlayer", methodName = "updateGodModeKey")
    public static class SkipGodModeKey {
        @Patch.OnEnter(skipOn = true)
        public static boolean enter(@Patch.This Object self) {
            return Patches.skipForNpc(self, "SkipGodModeKey");
        }
    }

    /** NPCs ignore a debug key (updateEnableModelsKey). */
    @Patch(className = "zombie.characters.IsoPlayer", methodName = "updateEnableModelsKey")
    public static class SkipEnableModelsKey {
        @Patch.OnEnter(skipOn = true)
        public static boolean enter(@Patch.This Object self) {
            return Patches.skipForNpc(self, "SkipEnableModelsKey");
        }
    }

    /** NPCs ignore a debug key (updateChangeCharacterKey). */
    @Patch(className = "zombie.characters.IsoPlayer", methodName = "updateChangeCharacterKey")
    public static class SkipChangeCharacterKey {
        @Patch.OnEnter(skipOn = true)
        public static boolean enter(@Patch.This Object self) {
            return Patches.skipForNpc(self, "SkipChangeCharacterKey");
        }
    }

    /** NPCs ignore the mouse cursor (updateCursorVisibility). */
    @Patch(className = "zombie.characters.IsoPlayer", methodName = "updateCursorVisibility")
    public static class SkipCursorVisibility {
        @Patch.OnEnter(skipOn = true)
        public static boolean enter(@Patch.This Object self) {
            return Patches.skipForNpc(self, "SkipCursorVisibility");
        }
    }
}
