package childrenofapocalypse;

import java.lang.reflect.Field;
import java.util.Optional;
import se.krka.kahlua.integration.annotations.LuaMethod;

/** Dev helpers callable from Lua, mostly for live inspection via tools/pzlua. */
public class DevTools {
    /** Read any field (private too, inherited too) of a Java object. */
    @LuaMethod(name = "coaDevField", global = true)
    public static Object field(Object obj, String name) {
        if (obj == null) return "nil object"; // obj can be nil from Lua
        return findField(obj.getClass(), name)
                .map(f -> {
                    try {
                        return f.get(obj);
                    } catch (Throwable t) {
                        return "error: " + t;
                    }
                })
                .orElse("no field " + name + " on " + obj.getClass().getName());
    }

    public static Optional<Field> findField(Class<?> c, String name) {
        for (; c != null; c = c.getSuperclass()) { // getSuperclass() ends the chain with null
            try {
                Field f = c.getDeclaredField(name);
                f.setAccessible(true);
                return Optional.of(f);
            } catch (NoSuchFieldException ignored) {
            }
        }
        return Optional.empty();
    }
}
