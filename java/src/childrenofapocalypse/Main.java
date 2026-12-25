package childrenofapocalypse;

import zombie.Lua.LuaManager;

/** ZombieBuddy runs Main.main() once, when it loads this mod's jar. */
public class Main {
    public static final String VERSION = "0.0.1";

    public static void main(String[] args) {
        System.out.println("[COA-Java] Children of the Apocalypse Java " + VERSION
                + " loaded (java " + System.getProperty("java.version") + ")");
        loadBeforePatching();
        exposeLuaNow();
        DevServer.startIfEnabled();
        BridgeServer.start();
    }

    /**
     * ZombieBuddy patches us in right after main(). A class that is first
     * loaded while it rewrites another one is silently missed: ModelManager,
     * which IsoGameCharacter pulls in. Loaded now, it is patched as an
     * already loaded class.
     */
    static void loadBeforePatching() {
        try {
            Class.forName("zombie.core.skinnedmodel.ModelManager", false, Main.class.getClassLoader());
        } catch (Throwable t) {
            System.out.println("[COA-Java] loading ModelManager early failed (no body meshes of our own): " + t);
        }
    }

    /**
     * ZombieBuddy exposes our @LuaMethod globals only on the next Lua reset,
     * which comes after the game has started. Expose them into the current
     * Lua environment too, so Lua can call them in the first session.
     */
    private static void exposeLuaNow() {
        try {
            if (LuaManager.exposer != null) { // the game sets it once Lua is up
                LuaManager.exposer.exposeGlobalFunctions(new LuaApi());
                LuaManager.exposer.exposeGlobalFunctions(new DevServer());
                LuaManager.exposer.exposeGlobalFunctions(new Npcs());
                LuaManager.exposer.exposeGlobalFunctions(new DevTools());
                LuaManager.exposer.exposeGlobalFunctions(new NpcStore());
                LuaManager.exposer.exposeGlobalFunctions(new BridgeServer());
                LuaManager.exposer.exposeGlobalFunctions(new MapMarks());
                LuaManager.exposer.exposeGlobalFunctions(new ChildBodies());
                LuaManager.exposer.exposeGlobalFunctions(new BodyMeshes());
                LuaManager.exposer.exposeGlobalFunctions(new LookCapture());
                LuaManager.exposer.exposeGlobalFunctions(new Mom());
                System.out.println("[COA-Java] Lua globals exposed into the current Lua env");
            } else {
                System.out.println("[COA-Java] Lua not up yet, ZombieBuddy will expose the globals later");
            }
        } catch (Throwable t) {
            System.out.println("[COA-Java] exposing Lua globals failed: " + t);
        }
    }
}
