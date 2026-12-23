package childrenofapocalypse;

import java.util.ArrayList;
import java.util.IdentityHashMap;
import java.util.List;
import java.util.Map;
import java.util.Optional;

/**
 * The bodies a save must not lose when something fails (pure: no game).
 * NpcStore writes the whole file at each save, so what it leaves out is gone:
 *
 * - a body that could not be rebuilt goes back in the file as it was, and is
 *   tried again the next time the game is loaded;
 * - a body that could not be saved goes in as it last was.
 *
 * N: the NPC (the game's IsoPlayer).
 */
final class KeptBodies<N> {
    private final List<NpcFile.Body> unbuilt = new ArrayList<>();
    private final Map<N, NpcFile.Body> lastGood = new IdentityHashMap<>();

    /** Another game: nothing of the last one. */
    void clear() {
        unbuilt.clear();
        lastGood.clear();
    }

    void notBuilt(NpcFile.Body body) {
        unbuilt.add(body);
    }

    List<NpcFile.Body> unbuilt() {
        return List.copyOf(unbuilt);
    }

    /** npc was rebuilt from this body. */
    void good(N npc, NpcFile.Body body) {
        lastGood.put(npc, body);
    }

    /** What to write for npc: saved now, else (empty: it failed) its last good body, if any. */
    Optional<NpcFile.Body> latest(N npc, Optional<NpcFile.Body> saved) {
        saved.ifPresent(body -> good(npc, body));
        return Optional.ofNullable(lastGood.get(npc)); // get() gives null when it has none
    }
}
