package childrenofapocalypse;

import java.lang.reflect.Field;
import java.util.ArrayList;
import java.util.List;
import java.util.Optional;
import se.krka.kahlua.integration.annotations.LuaMethod;
import se.krka.kahlua.vm.KahluaTable;
import zombie.Lua.LuaManager;
import zombie.ReanimatedPlayers;
import zombie.SharedDescriptors;
import zombie.characters.IsoGameCharacter;
import zombie.characters.IsoPlayer;
import zombie.characters.IsoZombie;
import zombie.characters.SurvivorDesc;
import zombie.core.ImmutableColor;
import zombie.core.skinnedmodel.visual.HumanVisual;
import zombie.inventory.InventoryItem;
import zombie.inventory.InventoryItemFactory;
import zombie.iso.BuildingDef;
import zombie.iso.IsoCell;
import zombie.iso.IsoGridSquare;
import zombie.iso.IsoMovingObject;
import zombie.iso.IsoWorld;
import zombie.iso.objects.IsoDeadBody;

/**
 * The child's mom: one zombie, always the same (COA/app/MomService).
 *
 * The game forgets who its zombies are once they are out of sight, but for one
 * kind: a player who died and rose. Those it keeps whole, looks, clothes and mod
 * data, in the save's reanimated.bin, and puts back when their area is loaded
 * (ReanimatedPlayers). So she is made as one of them, the way
 * IsoDeadBody.reanimate does it. Her mark in her mod data says whose mom she is;
 * her corpse has it too: the game copies it.
 *
 * Untested in the game.
 */
public final class Mom {
    private static final String MARK = "COAMom";
    /** The least rotten a zombie can look: she is to be recognized. */
    private static final int FRESH = 1;
    /** Her corpse lies at most this far from where she was last seen (tiles). */
    private static final int CORPSE_NEAR = 3;

    /** ReanimatedPlayers.zombies, private: those out of the world. Empty if the game changed it. */
    private static final Optional<Field> kept = DevTools.findField(ReanimatedPlayers.class, "zombies");

    private static KahluaTable spot(double x, double y, double z) {
        KahluaTable t = LuaManager.platform.newTable();
        t.rawset("x", x);
        t.rawset("y", y);
        t.rawset("z", z);
        return t;
    }

    private static boolean marked(IsoMovingObject o, String mark) {
        return o.hasModData() && mark.equals(o.getModData().rawget(MARK));
    }

    /** The homes nobody has been in, from min to max tiles away: { { x, y, x2, y2 }, ... }. */
    @LuaMethod(name = "coaMomHouses", global = true)
    public static KahluaTable houses(double x, double y, double min, double max) {
        KahluaTable out = LuaManager.platform.newTable();
        int n = 0;
        for (BuildingDef b : IsoWorld.instance.getMetaGrid().getBuildings()) {
            double away = Math.hypot((b.getX() + b.getX2()) / 2.0 - x, (b.getY() + b.getY2()) / 2.0 - y);
            if (away < min || away > max || !b.isResidential() || b.isHasBeenVisited()) continue;
            KahluaTable t = LuaManager.platform.newTable();
            t.rawset("x", (double) b.getX());
            t.rawset("y", (double) b.getY());
            t.rawset("x2", (double) b.getX2());
            t.rawset("y2", (double) b.getY2());
            out.rawset(++n, t);
        }
        return out;
    }

    /** Somewhere to stand in the home with that corner, once all of it is loaded; else null. */
    @LuaMethod(name = "coaMomSpot", global = true)
    public static KahluaTable spotIn(double x, double y) {
        for (BuildingDef b : IsoWorld.instance.getMetaGrid().getBuildings()) {
            if (b.getX() != (int) x || b.getY() != (int) y || !b.isResidential()) continue;
            if (!b.isFullyStreamedIn()) return null; // nil, for Lua
            IsoGridSquare sq = b.getFreeSquareInRoom();
            return sq == null ? null : spot(sq.getX(), sq.getY(), sq.getZ());
        }
        return null;
    }

    private static float number(KahluaTable t, String key) {
        return ((Number) t.rawget(key)).floatValue();
    }

    private static ImmutableColor color(Object o) {
        KahluaTable t = (KahluaTable) o;
        return new ImmutableColor(number(t, "r"), number(t, "g"), number(t, "b"), 1f);
    }

    /**
     * Makes her there. look: { hair = a style's id, hairColor = { r, g, b },
     * clothes = { { type, color? }, ... } }. False: nowhere to stand there.
     */
    @LuaMethod(name = "coaMomMake", global = true)
    public static boolean make(String mark, KahluaTable look, double x, double y, double z) {
        IsoCell cell = IsoWorld.instance.getCell();
        IsoGridSquare sq = cell.getGridSquare(x, y, z);
        if (sq == null) return false;

        SurvivorDesc desc = new SurvivorDesc();
        desc.setFemale(true);
        IsoZombie mom = new IsoZombie(cell, desc, -1);
        HumanVisual visual = mom.getHumanVisual();
        visual.zombieRotStage = FRESH;
        visual.setHairModel((String) look.rawget("hair"));
        ImmutableColor hair = color(look.rawget("hairColor"));
        visual.setHairColor(hair);
        visual.setNaturalHairColor(hair);
        dress(mom, (KahluaTable) look.rawget("clothes"));

        mom.setX(sq.getX() + 0.5f);
        mom.setY(sq.getY() + 0.5f);
        mom.setZ(sq.getZ());
        mom.setCurrent(sq);
        mom.setMovingSquareNow();
        mom.getModData().rawset(MARK, mark);
        mom.walkVariant = "ZombieWalk";
        mom.DoZombieStats();
        mom.setReanimatedPlayer(true);
        mom.getDescriptor().setID(0);
        SharedDescriptors.createPlayerZombieDescriptor(mom);
        if (!cell.getZombieList().contains(mom)) cell.getZombieList().add(mom);
        if (!cell.getObjectList().contains(mom)) cell.getAddList().add(mom);
        mom.onWornItemsChanged();
        return true;
    }

    /** A kept zombie wears real items: the game reads her clothes from them. */
    private static void dress(IsoGameCharacter mom, KahluaTable clothes) {
        for (int i = 1; clothes.rawget(i) instanceof KahluaTable piece; i++) {
            InventoryItem item = InventoryItemFactory.CreateItem((String) piece.rawget("type"));
            if (item == null) { // the game has it no more
                System.out.println("[COA-Java] mom: no such item: " + piece.rawget("type"));
                continue;
            }
            if (piece.rawget("color") != null && item.getVisual() != null) {
                item.getVisual().setTint(color(piece.rawget("color")));
                item.synchWithVisual();
            }
            mom.getInventory().AddItem(item);
            mom.setWornItem(item.getBodyLocation(), item);
        }
    }

    private static Optional<IsoZombie> inWorld(String mark) {
        for (IsoZombie z : IsoWorld.instance.getCell().getZombieList()) {
            if (z.isReanimatedPlayer() && marked(z, mark)) return Optional.of(z);
        }
        return Optional.empty();
    }

    /** Null: nobody, or it was before the game was loaded. */
    private static IsoGameCharacter killer(IsoMovingObject her) {
        return her instanceof IsoDeadBody corpse ? corpse.getKilledBy() : ((IsoGameCharacter) her).getAttackedBy();
    }

    /** Those the game keeps out of the world (the live list). */
    @SuppressWarnings("unchecked")
    private static List<IsoZombie> away() {
        if (kept.isEmpty()) return new ArrayList<>();
        try {
            return (List<IsoZombie>) kept.get().get(ReanimatedPlayers.instance);
        } catch (IllegalAccessException e) {
            LogOnce.error("reading the kept zombies", e);
            return new ArrayList<>();
        }
    }

    private static Optional<IsoDeadBody> corpse(String mark, int x, int y, int z) {
        for (int dx = -CORPSE_NEAR; dx <= CORPSE_NEAR; dx++) {
            for (int dy = -CORPSE_NEAR; dy <= CORPSE_NEAR; dy++) {
                IsoGridSquare sq = IsoWorld.instance.getCell().getGridSquare(x + dx, y + dy, z);
                if (sq == null) continue;
                for (IsoMovingObject o : sq.getStaticMovingObjects()) {
                    if (o instanceof IsoDeadBody body && marked(body, mark)) return Optional.of(body);
                }
            }
        }
        return Optional.empty();
    }

    /**
     * Where she is: { x, y, z, dead, byPlayer, body } in the world (byPlayer: they killed
     * her; body: the zombie, or the corpse), { x, y, z, away = true } out of it. Null: nowhere. (x, y, z): where
     * she was last.
     */
    @LuaMethod(name = "coaMomFind", global = true)
    public static KahluaTable find(String mark, double x, double y, double z) {
        Optional<? extends IsoMovingObject> body = inWorld(mark);
        boolean dead = body.isPresent() && ((IsoZombie) body.get()).isDead();
        if (body.isEmpty()) {
            body = corpse(mark, (int) x, (int) y, (int) z);
            dead = body.isPresent();
        }
        if (body.isPresent()) {
            KahluaTable t = spot(body.get().getX(), body.get().getY(), body.get().getZ());
            t.rawset("dead", dead);
            t.rawset("byPlayer", dead && killer(body.get()) == IsoPlayer.players[0]);
            t.rawset("body", body.get());
            return t;
        }
        for (IsoZombie m : away()) {
            if (!marked(m, mark)) continue;
            KahluaTable t = spot(m.getX(), m.getY(), m.getZ());
            t.rawset("away", true);
            return t;
        }
        return null; // nil, for Lua
    }

    /** Takes her out of the game, if she is a zombie (a corpse stays). */
    @LuaMethod(name = "coaMomRemove", global = true)
    public static void remove(String mark) {
        inWorld(mark).ifPresent(mom -> {
            mom.removeFromWorld(); // the game now keeps her...
            mom.removeFromSquare();
        });
        away().removeIf(mom -> marked(mom, mark)); // ...no more
    }
}
