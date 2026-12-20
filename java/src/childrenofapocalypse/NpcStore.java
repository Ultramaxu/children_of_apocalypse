package childrenofapocalypse;

import java.io.File;
import java.io.IOException;
import java.nio.BufferOverflowException;
import java.nio.ByteBuffer;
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
 * injuries, clothes, inventory and stats all persist, into coa_npcs.bin in
 * the current save folder. Vanilla does not save them: they are not in its
 * player database.
 *
 * Loading rebuilds each body the way a multiplayer client builds a remote
 * player: new IsoPlayer(cell), then load(). A body whose square is not loaded
 * yet waits in pending until placePending() finds it.
 *
 * Java state outlives a game: going back to the menu and loading another save
 * keeps the JVM. So loadAll() starts from scratch, and saveAll() only writes
 * NPCs that are in the current world.
 *
 * File: int magic, int format, int worldVersion, int count, then per NPC:
 * float x, y, z, int length, length bytes of IsoPlayer.save.
 */
public class NpcStore {
    private static final int MAGIC = 0x434F414E; // "COAN"
    private static final int FORMAT = 1;
    private static final String FILE = "coa_npcs.bin";

    private static final class Pending {
        final float x, y, z;
        final byte[] data;
        final int worldVersion;
        Pending(float x, float y, float z, byte[] data, int worldVersion) {
            this.x = x; this.y = y; this.z = z; this.data = data; this.worldVersion = worldVersion;
        }
    }

    private static final List<Pending> pending = new ArrayList<>();

    private static File file() {
        return ZomboidFileSystem.instance.getFileInCurrentSave(FILE);
    }

    /** Lua OnSave: write every living registered NPC. Returns how many. */
    @LuaMethod(name = "coaNpcSaveAll", global = true)
    public static int saveAll() {
        List<byte[]> blobs = new ArrayList<>();
        List<float[]> positions = new ArrayList<>();
        IsoCell world = IsoWorld.instance.getCell();
        for (IsoPlayer npc : Npcs.all) {
            if (npc.isDead() || !world.getObjectList().contains(npc)) continue;
            saveOne(npc).ifPresent(blob -> {
                blobs.add(blob);
                positions.add(new float[] { npc.getX(), npc.getY(), npc.getZ() });
            });
        }
        // NPCs still waiting to be placed must not be lost by this save.
        for (Pending p : pending) {
            blobs.add(p.data);
            positions.add(new float[] { p.x, p.y, p.z });
        }
        int size = 16;
        for (byte[] b : blobs) size += 16 + b.length;
        ByteBuffer out = ByteBuffer.allocate(size);
        out.putInt(MAGIC).putInt(FORMAT).putInt(IsoWorld.getWorldVersion()).putInt(blobs.size());
        for (int i = 0; i < blobs.size(); i++) {
            float[] pos = positions.get(i);
            out.putFloat(pos[0]).putFloat(pos[1]).putFloat(pos[2]);
            out.putInt(blobs.get(i).length).put(blobs.get(i));
        }
        try {
            File f = file();
            File tmp = new File(f.getPath() + ".tmp");
            Files.write(tmp.toPath(), out.array());
            Files.move(tmp.toPath(), f.toPath(), StandardCopyOption.REPLACE_EXISTING, StandardCopyOption.ATOMIC_MOVE);
            System.out.println("[COA-Java] saved " + blobs.size() + " NPC(s) to " + f);
            return blobs.size();
        } catch (IOException e) {
            System.out.println("[COA-Java] saving NPCs failed: " + e);
            return -1;
        }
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

    /** Lua, at game start: read the file and place what can be placed. */
    @LuaMethod(name = "coaNpcLoadAll", global = true)
    public static int loadAll() {
        // A new game: forget NPCs and pending bodies from any earlier game in this JVM.
        Npcs.all.clear();
        pending.clear();
        File f = file();
        if (!f.exists()) return 0;
        try {
            ByteBuffer in = ByteBuffer.wrap(Files.readAllBytes(f.toPath()));
            if (in.getInt() != MAGIC) throw new IOException("not a COA NPC file");
            int format = in.getInt();
            if (format != FORMAT) throw new IOException("unknown format " + format);
            int worldVersion = in.getInt();
            int count = in.getInt();
            for (int i = 0; i < count; i++) {
                float x = in.getFloat(), y = in.getFloat(), z = in.getFloat();
                byte[] data = new byte[in.getInt()];
                in.get(data);
                pending.add(new Pending(x, y, z, data, worldVersion));
            }
            System.out.println("[COA-Java] read " + count + " NPC(s) from " + f);
        } catch (Throwable t) {
            System.out.println("[COA-Java] reading NPCs failed: " + t);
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
            Pending p = pending.get(i);
            IsoGridSquare sq = cell.getGridSquare((int) p.x, (int) p.y, (int) p.z);
            if (sq == null) continue; // the game returns null for squares not loaded yet
            pending.remove(i);
            if (build(cell, sq, p).isPresent()) placed++;
        }
        return placed;
    }

    @LuaMethod(name = "coaNpcPendingCount", global = true)
    public static int pendingCount() {
        return pending.size();
    }

    /** The i-th registered NPC (0-based). Returns nil to Lua when there is none: Lua's "nothing". */
    @LuaMethod(name = "coaNpcGet", global = true)
    public static IsoPlayer get(int i) {
        return i >= 0 && i < Npcs.all.size() ? Npcs.all.get(i) : null;
    }

    private static Optional<IsoPlayer> build(IsoCell cell, IsoGridSquare sq, Pending p) {
        try {
            IsoPlayer npc = new IsoPlayer(cell);
            npc.load(ByteBuffer.wrap(p.data), p.worldVersion, false);
            npc.setX(p.x);
            npc.setY(p.y);
            npc.setZ(p.z);
            npc.setLastX(p.x);
            npc.setLastY(p.y);
            npc.setLastZ(p.z);
            npc.setNextX(p.x);
            npc.setNextY(p.y);
            npc.setCurrent(sq);
            if (!sq.getMovingObjects().contains(npc)) sq.getMovingObjects().add(npc);
            if (!cell.getObjectList().contains(npc)) cell.getObjectList().add(npc);
            npc.setNpc(true);
            npc.setSceneCulled(false);
            Npcs.register(npc);
            System.out.println("[COA-Java] placed NPC " + npc + " at " + p.x + "," + p.y + "," + p.z);
            return Optional.of(npc);
        } catch (Throwable t) {
            LogOnce.error("rebuilding an NPC", t);
            return Optional.empty();
        }
    }
}
