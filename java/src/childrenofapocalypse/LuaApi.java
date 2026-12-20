package childrenofapocalypse;

import se.krka.kahlua.integration.annotations.LuaMethod;

/** Global functions Lua can call. */
public class LuaApi {
    @LuaMethod(name = "coaJavaPing", global = true)
    public static String coaJavaPing() {
        return "pong from Java " + Main.VERSION
                + ", IsoPlayer.update patch seen: " + Patches.playerUpdateSeen;
    }
}
