package childrenofapocalypse;

import java.util.Collections;
import java.util.Map;
import java.util.Optional;
import java.util.WeakHashMap;
import se.krka.kahlua.integration.annotations.LuaMethod;
import zombie.GameWindow;
import zombie.characters.IsoPlayer;
import zombie.core.skinnedmodel.ModelManager;
import zombie.core.skinnedmodel.model.Model;

/**
 * NPCs with a body mesh of our own. The game picks a character's body in
 * ModelManager.getBodyModel, one male and one female for everyone;
 * Patches.OwnBodyMesh has it return ours for these.
 *
 * The mesh is loaded as the game loads its own bodies: against the shared
 * human animations. The skin texture, clothes and hair go on as usual.
 *
 * Methods called from patches are public: patch code is inlined into game
 * classes in other packages.
 */
public final class BodyMeshes {
    private static final long LOAD_TIMEOUT_MS = 3000;
    private static final String SHADER = "basicEffect"; // what the game gives its bodies

    private static final Map<Object, Model> byCharacter = Collections.synchronizedMap(new WeakHashMap<>());

    public BodyMeshes() {} // for exposeGlobalFunctions

    /**
     * Give this NPC a body mesh from media/models_X ("Skinned/COA/GirlBody",
     * no extension). Reset its model afterwards. Returns false (and logs why)
     * when the mesh cannot be loaded: the NPC keeps the game's body.
     */
    @LuaMethod(name = "coaNpcSetBodyMesh", global = true)
    public static boolean set(IsoPlayer npc, String mesh) {
        if (npc == null || mesh == null) return false; // either can be nil from Lua
        try {
            Optional<Model> model = load(mesh);
            model.ifPresent(m -> byCharacter.put(npc, m));
            if (model.isEmpty()) System.out.println("[COA-Java] body mesh not loaded: " + mesh);
            return model.isPresent();
        } catch (Exception e) {
            System.out.println("[COA-Java] body mesh failed: " + mesh + ": " + e);
            return false;
        }
    }

    /** This character's own body mesh, if it was given one. */
    public static Optional<Model> of(Object character) {
        return byCharacter.isEmpty() ? Optional.empty() : Optional.ofNullable(byCharacter.get(character));
    }

    /** Loads the mesh, or finds it loaded, and waits for it: an unfinished model has no skeleton to animate. */
    private static Optional<Model> load(String mesh) throws InterruptedException {
        // The texture is null as for the game's bodies: each character's skin is made separately.
        ModelManager models = ModelManager.instance;
        if (models.tryGetLoadedModel(mesh, null, false, SHADER, false) == null) {
            models.loadAdditionalModel(mesh, null, false, SHADER);
        }
        Model model = models.tryGetLoadedModel(mesh, null, false, SHADER, false);
        if (model == null) return Optional.empty(); // the game's "not found"
        long giveUp = System.currentTimeMillis() + LOAD_TIMEOUT_MS;
        while (!model.isReady() && !model.isFailure() && System.currentTimeMillis() < giveUp) {
            GameWindow.fileSystem.updateAsyncTransactions(); // finishes loads on this thread, as the game does when it waits
            Thread.sleep(5);
        }
        return model.isReady() ? Optional.of(model) : Optional.empty();
    }
}
