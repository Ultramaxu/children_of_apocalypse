package childrenofapocalypse;

import java.io.File;
import java.io.IOException;
import java.nio.BufferOverflowException;
import java.nio.ByteBuffer;
import java.nio.charset.StandardCharsets;
import java.nio.file.Files;
import java.nio.file.StandardCopyOption;
import java.util.ArrayList;
import java.util.List;
import java.util.Optional;
import se.krka.kahlua.integration.annotations.LuaMethod;
import zombie.ZomboidFileSystem;
import zombie.characters.IsoPlayer;
import zombie.iso.IsoCell;
import zombie.iso.IsoGridSquare;
import zombie.iso.IsoWorld;

/**
 * Saves our NPC bodies with the game's own IsoPlayer.save, so health,
 * injuries, clothes, inventory and stats all persist, into coa_npcs.json in
 * the current save folder. Vanilla does not save them: they are not in its
 * player database.
 *
 * The file is a NpcBodies record (docs/records.md, NpcFile). The old binary
 * coa_npcs.bin is read as coa/v0 when there is no JSON file yet, and left
 * where it is. A file we can't read (from a newer mod, or damaged) is never
 * overwritten: saving is off for that game, and the log says why. A single
 * body that cannot be rebuilt or saved stays in the file (KeptBodies).
 *
 * Loading rebuilds each body the way a multiplayer client builds a remote
 * player: new IsoPlayer(cell), then load(). A body whose square is not loaded
 * yet waits in pending until placePending() finds it. So does one the game took
 * out of the world because the player went far (keep), and one the player has
 * brought next to them (placeWaiting).
 *
 * Java state outlives a game: going back to the menu and loading another save
 * keeps the JVM. So loadAll() starts from scratch, and saveAll() only writes
 * NPCs of the current game.
 */
public class NpcStore {
    private static final String FILE = "coa_npcs.json";
    private static final String LEGACY_FILE = "coa_npcs.bin";

    private static final List<NpcFile.Body> pending = new ArrayList<>();
    private static final KeptBodies<IsoPlayer> kept = new KeptBodies<>();
    /** Set when this game's file could not be read: we must not overwrite it. */
    private static boolean refused = false;

    private static File file(String name) {
        return ZomboidFileSystem.instance.getFileInCurrentSave(name);
    }

    /**
     * Lua OnSave: write every living registered NPC. Returns how many bodies
     * are in the file, -1 when one of them, or the file, could not be saved.
     */
    @LuaMethod(name = "coaNpcSaveAll", global = true)
    public static int saveAll() {
        if (refused) {
            System.out.println("[COA-Java] not saving NPCs: this save's NPC file could not be read (see above)");
            return -1;
        }
        // First in the file is placed last: a child who is here now stays the one adopted.
        List<NpcFile.Body> bodies = new ArrayList<>(kept.unbuilt());
        boolean allSaved = true;
        for (IsoPlayer npc : Npcs.all) {
            // One out of the world is saved too: the game takes him out when the player goes far.
            if (npc.isDead() || Npcs.fromAnotherGame()) continue;
            Optional<NpcFile.Body> saved = bodyOf(npc);
            allSaved &= saved.isPresent();
            kept.latest(npc, saved).ifPresent(bodies::add);
        }
        // NPCs still waiting to be placed must not be lost by this save.
        bodies.addAll(pending);
        String json = NpcFile.encode(new NpcFile.Bodies(IsoWorld.getWorldVersion(), bodies), System.currentTimeMillis());
        try {
            File f = file(FILE);
            File tmp = new File(f.getPath() + ".tmp");
            Files.writeString(tmp.toPath(), json, StandardCharsets.UTF_8);
            Files.move(tmp.toPath(), f.toPath(), StandardCopyOption.REPLACE_EXISTING, StandardCopyOption.ATOMIC_MOVE);
            System.out.println("[COA-Java] saved " + bodies.size() + " NPC(s) to " + f);
            return allSaved ? bodies.size() : -1;
        } catch (IOException e) {
            System.out.println("[COA-Java] saving NPCs failed: " + e);
            return -1;
        }
    }

    private static Optional<NpcFile.Body> bodyOf(IsoPlayer npc) {
        return saveOne(npc).map(blob ->
                new NpcFile.Body(npc.getX(), npc.getY(), npc.getZ(), IsoWorld.getWorldVersion(), blob));
    }

    /**
     * Lua: keep this NPC whole, to put back in the world once his square is
     * loaded. False if he could not be saved: then he is still registered, and
     * the caller leaves him where he is.
     */
    @LuaMethod(name = "coaNpcKeep", global = true)
    public static boolean keep(IsoPlayer npc) {
        if (npc == null || npc.isDead()) return false; // npc can be nil from Lua
        Optional<NpcFile.Body> body = bodyOf(npc);
        if (body.isEmpty()) return false;
        pending.add(body.get());
        Npcs.unregister(npc);
        System.out.println("[COA-Java] keeping NPC " + npc + " from " + npc.getX() + "," + npc.getY() + "," + npc.getZ());
        return true;
    }

    /** Lua: put the last waiting body there, now. False if none waits, or it did not work (it is kept). */
    @LuaMethod(name = "coaNpcPlaceWaiting", global = true)
    public static boolean placeWaiting(double x, double y, double z) {
        if (pending.isEmpty()) return false;
        int last = pending.size() - 1; // the first to be placed, so the one adopted
        pending.set(last, pending.get(last).at(x, y, z));
        return placePending() > 0;
    }

    private static Optional<byte[]> saveOne(IsoPlayer npc) {
        for (int size = 64 * 1024; size <= 64 * 1024 * 1024; size *= 2) {
            ByteBuffer buf = ByteBuffer.allocate(size);
            try {
                npc.save(buf, false);
                byte[] blob = new byte[buf.position()];
                buf.flip();
                buf.get(blob);
                return Optional.of(blob);
            } catch (BufferOverflowException e) {
                // a big inventory: try a bigger buffer
            } catch (Throwable t) {
                LogOnce.error("saving NPC " + npc, t);
                return Optional.empty();
            }
        }
        System.out.println("[COA-Java] NPC " + npc + " too big to save");
        return Optional.empty();
    }

    /** The bodies saved in this game: the JSON record, else the old binary file. */
    private static Optional<NpcFile.Bodies> read() throws IOException, Records.RecordException {
        File f = file(FILE);
        if (f.exists()) {
            System.out.println("[COA-Java] reading NPCs from " + f);
            return Optional.of(NpcFile.decode(Files.readString(f.toPath(), StandardCharsets.UTF_8)));
        }
        File legacy = file(LEGACY_FILE);
        if (legacy.exists()) {
            System.out.println("[COA-Java] reading NPCs from the old file " + legacy + " (coa/v0)");
            return Optional.of(NpcFile.decodeLegacy(Files.readAllBytes(legacy.toPath())));
        }
        return Optional.empty();
    }

    /** Lua, at game start: read the file and place what can be placed. */
    @LuaMethod(name = "coaNpcLoadAll", global = true)
    public static int loadAll() {
        // A new game: forget NPCs and pending bodies from any earlier game in this JVM.
        Npcs.all.clear();
        pending.clear();
        kept.clear();
        refused = false;
        try {
            Optional<NpcFile.Bodies> saved = read();
            if (saved.isEmpty()) return 0;
            pending.addAll(saved.get().bodies());
            System.out.println("[COA-Java] read " + pending.size() + " NPC(s)");
        } catch (Throwable t) {
            refused = true;
            System.out.println("[COA-Java] reading NPCs failed, and they won't be saved over: " + t);
            t.printStackTrace(System.out);
            return 0;
        }
        return placePending();
    }

    /** Lua, every second while some are pending: place NPCs whose square is loaded. */
    @LuaMethod(name = "coaNpcPlacePending", global = true)
    public static int placePending() {
        int placed = 0;
        IsoCell cell = IsoWorld.instance.getCell();
        for (int i = pending.size() - 1; i >= 0; i--) {
            NpcFile.Body b = pending.get(i);
            IsoGridSquare sq = cell.getGridSquare((int) b.x(), (int) b.y(), (int) b.z());
            if (sq == null) continue; // the game returns null for squares not loaded yet
            pending.remove(i);
            Optional<IsoPlayer> npc = build(cell, sq, b);
            if (npc.isPresent()) {
                kept.good(npc.get(), b);
                placed++;
            } else {
                kept.notBuilt(b);
                System.out.println("[COA-Java] that NPC stays in the save file, to try again at the next load");
            }
        }
        return placed;
    }

    @LuaMethod(name = "coaNpcPendingCount", global = true)
    public static int pendingCount() {
        return pending.size();
    }

    /** How many could not be rebuilt since the game was loaded (they stay in the file). */
    @LuaMethod(name = "coaNpcUnbuiltCount", global = true)
    public static int unbuiltCount() {
        return kept.unbuilt().size();
    }

    /** Could this save's file not be read? Then it is not written either. */
    @LuaMethod(name = "coaNpcSavingOff", global = true)
    public static boolean savingOff() {
        return refused;
    }

    /** The i-th registered NPC (0-based). Returns nil to Lua when there is none: Lua's "nothing". */
    @LuaMethod(name = "coaNpcGet", global = true)
    public static IsoPlayer get(int i) {
        return i >= 0 && i < Npcs.all.size() ? Npcs.all.get(i) : null;
    }

    private static Optional<IsoPlayer> build(IsoCell cell, IsoGridSquare sq, NpcFile.Body b) {
        try {
            IsoPlayer npc = new IsoPlayer(cell);
            npc.load(ByteBuffer.wrap(b.data()), b.worldVersion(), false);
            npc.setX(b.x());
            npc.setY(b.y());
            npc.setZ(b.z());
            npc.setLastX(b.x());
            npc.setLastY(b.y());
            npc.setLastZ(b.z());
            npc.setNextX(b.x());
            npc.setNextY(b.y());
            npc.setCurrent(sq);
            if (!sq.getMovingObjects().contains(npc)) sq.getMovingObjects().add(npc);
            if (!cell.getObjectList().contains(npc)) cell.getObjectList().add(npc);
            npc.setNpc(true);
            npc.setSceneCulled(false);
            Npcs.register(npc);
            System.out.println("[COA-Java] placed NPC " + npc + " at " + b.x() + "," + b.y() + "," + b.z());
            return Optional.of(npc);
        } catch (Throwable t) {
            LogOnce.error("rebuilding an NPC", t);
            return Optional.empty();
        }
    }
}
