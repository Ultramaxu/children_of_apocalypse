package childrenofapocalypse;

import me.zed_0xff.zombie_buddy.Patch;

/** Spike: prove we can run our code inside game classes. */
public class Patches {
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
}
