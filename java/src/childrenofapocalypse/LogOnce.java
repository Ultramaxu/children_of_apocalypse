package childrenofapocalypse;

import java.util.Set;
import java.util.concurrent.ConcurrentHashMap;

/**
 * Logs each distinct error once: code that runs every frame (patches,
 * rendering) would otherwise flood console.txt. Errors are told apart by
 * where they happened plus the exception's class and message.
 */
public final class LogOnce {
    private static final Set<String> seen = ConcurrentHashMap.newKeySet();

    private LogOnce() {}

    public static void error(String where, Throwable t) {
        if (!seen.add(where + ": " + t)) return;
        System.out.println("[COA-Java] " + where + " failed: " + t);
        t.printStackTrace(System.out);
    }
}
