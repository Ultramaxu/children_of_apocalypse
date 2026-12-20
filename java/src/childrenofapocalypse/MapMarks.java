package childrenofapocalypse;

import java.lang.reflect.Field;
import java.util.Optional;
import se.krka.kahlua.integration.annotations.LuaMethod;
import se.krka.kahlua.vm.KahluaTable;
import zombie.Lua.LuaManager;
import zombie.inventory.types.MapItem;
import zombie.worldMap.symbols.WorldMapBaseSymbol;
import zombie.worldMap.symbols.WorldMapSymbols;
import zombie.worldMap.symbols.WorldMapTextSymbol;
import zombie.worldMap.symbols.WorldMapTextureSymbol;

/**
 * The player's world map: reading their notes (text annotations), and our
 * marks for his places (a symbol with a label under it). Works on the map's
 * own symbols (MapItem.getSingleton()), so the map need not be open, and the
 * game saves them with the map.
 *
 * Our marks are found again by what they are (symbol, label text) and exactly
 * where: nothing the player made is ever removed.
 */
public final class MapMarks {
    private static final float SCALE = 0.666f;   // vanilla ISMap.SCALE
    private static final float LABEL_DY = 12f;   // tiles below the symbol
    private static final float SAME = 0.01f;     // positions within this are the same

    public MapMarks() {} // for exposeGlobalFunctions

    private static Optional<WorldMapSymbols> symbols() {
        MapItem map = MapItem.getSingleton(); // null until the world map is loaded
        return map == null ? Optional.empty() : Optional.ofNullable(map.getSymbols());
    }

    /** A symbol's position: in package-private fields, read by reflection. */
    private static Optional<float[]> position(WorldMapBaseSymbol s) {
        Optional<Field> fx = DevTools.findField(WorldMapBaseSymbol.class, "x");
        Optional<Field> fy = DevTools.findField(WorldMapBaseSymbol.class, "y");
        if (fx.isEmpty() || fy.isEmpty()) return Optional.empty();
        try {
            return Optional.of(new float[] { fx.get().getFloat(s), fy.get().getFloat(s) });
        } catch (IllegalAccessException e) {
            LogOnce.error("reading a map symbol's position", e);
            return Optional.empty();
        }
    }

    private static String text(WorldMapTextSymbol t) {
        String u = t.getUntranslatedText(); // null when the text is a translation key
        return u != null ? u : String.valueOf(t.getTranslatedText());
    }

    /** The player's notes on their map: a Lua list of { text, x, y }. */
    @LuaMethod(name = "coaMapNotes", global = true)
    public static KahluaTable notes() {
        KahluaTable list = LuaManager.platform.newTable();
        try {
            symbols().ifPresent(s -> {
                int n = 0;
                for (int i = 0; i < s.getSymbolCount(); i++) {
                    WorldMapBaseSymbol sym = s.getSymbolByIndex(i);
                    if (!(sym instanceof WorldMapTextSymbol t) || !sym.isUserDefined()) continue;
                    Optional<float[]> p = position(sym);
                    if (p.isEmpty()) continue;
                    KahluaTable note = LuaManager.platform.newTable();
                    note.rawset("text", text(t));
                    note.rawset("x", (double) p.get()[0]);
                    note.rawset("y", (double) p.get()[1]);
                    list.rawset((double) ++n, note);
                }
            });
        } catch (Throwable t) {
            LogOnce.error("reading the map's notes", t);
        }
        return list;
    }

    /** Our mark: symbol (a MapSymbolDefinitions id, e.g. "House") at (x, y), the label under it. */
    @LuaMethod(name = "coaMapMarkAdd", global = true)
    public static boolean add(String symbol, String label, double x, double y, double r, double g, double b) {
        try {
            return symbols().map(s -> {
                WorldMapTextureSymbol tex = s.addTexture(symbol, (float) x, (float) y, (float) r, (float) g, (float) b, 1f);
                tex.setAnchor(0.5f, 0.5f);
                tex.setScale(SCALE);
                tex.setUserDefined(true); // the player may move or delete it like their own
                WorldMapTextSymbol text = s.addUntranslatedText(label, WorldMapSymbols.getDefaultTextLayerID(),
                        (float) x, (float) (y + LABEL_DY), (float) r, (float) g, (float) b, 1f);
                text.setAnchor(0.5f, 0.5f);
                text.setScale(SCALE);
                text.setUserDefined(true);
                s.invalidateLayout();
                return true;
            }).orElse(false);
        } catch (Throwable t) {
            LogOnce.error("adding a map mark", t);
            return false;
        }
    }

    /** Remove our mark made by add() with the same symbol, label and position. Returns how many symbols went. */
    @LuaMethod(name = "coaMapMarkRemove", global = true)
    public static int remove(String symbol, String label, double x, double y) {
        try {
            return symbols().map(s -> {
                int removed = 0;
                for (int i = s.getSymbolCount() - 1; i >= 0; i--) {
                    WorldMapBaseSymbol sym = s.getSymbolByIndex(i);
                    Optional<float[]> p = position(sym);
                    if (p.isEmpty()) continue;
                    boolean ours = sym instanceof WorldMapTextureSymbol tex && symbol.equals(tex.getSymbolID())
                            && near(p.get(), x, y)
                        || sym instanceof WorldMapTextSymbol t && label.equals(text(t))
                            && near(p.get(), x, y + LABEL_DY);
                    if (ours) {
                        s.removeSymbolByIndex(i);
                        removed++;
                    }
                }
                if (removed > 0) s.invalidateLayout();
                return removed;
            }).orElse(0);
        } catch (Throwable t) {
            LogOnce.error("removing a map mark", t);
            return 0;
        }
    }

    private static boolean near(float[] p, double x, double y) {
        return Math.abs(p[0] - x) < SAME && Math.abs(p[1] - y) < SAME;
    }
}
