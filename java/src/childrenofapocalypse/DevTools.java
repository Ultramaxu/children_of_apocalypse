package childrenofapocalypse;

import java.lang.reflect.Field;
import se.krka.kahlua.integration.annotations.LuaMethod;

/** Dev helpers callable from Lua, mostly for live inspection via tools/pzlua. */
public class DevTools {
    /** Read any field (private too, inherited too) of a Java object. */
    @LuaMethod(name = "coaDevField", global = true)
    public static Object field(Object obj, String name) {
        if (obj == null) return "nil object";
        Field f = findField(obj.getClass(), name);
        if (f == null) return "no field " + name + " on " + obj.getClass().getName();
        try {
            return f.get(obj);
        } catch (Throwable t) {
            return "error: " + t;
        }
    }

    public static Field findField(Class<?> c, String name) {
        for (; c != null; c = c.getSuperclass()) {
            try {
                Field f = c.getDeclaredField(name);
                f.setAccessible(true);
                return f;
            } catch (NoSuchFieldException ignored) {
            }
        }
        return null;
    }
}
