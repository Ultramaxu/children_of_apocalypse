package childrenofapocalypse;

import java.util.ArrayList;
import java.util.List;

/**
 * A small test runner (no framework in the mod): java/build.sh test. Tests
 * register themselves (test(name, body)); main runs them all. The same list
 * feeds mutation testing (tools/pitest.sh, through a JUnit adapter).
 */
public class TestMain {
    interface Test { void run() throws Exception; }

    record Named(String name, Test body) {}

    private static final List<Named> registered = new ArrayList<>();

    static void test(String name, Test t) {
        registered.add(new Named(name, t));
    }

    /** Every test, registered once. */
    static synchronized List<Named> all() {
        if (registered.isEmpty()) {
            SchemaTest.register();
            CommandsTest.register();
            RecordsTest.register();
            NpcFileTest.register();
            NpcFileTest.registerMoved();
            KeptBodiesTest.register();
            ProportionsTest.register();
            PicturesTest.register();
        }
        return List.copyOf(registered);
    }

    static void eq(Object actual, Object expected, String what) {
        if (!String.valueOf(actual).equals(String.valueOf(expected))) {
            throw new AssertionError(what + ": expected " + expected + ", got " + actual);
        }
    }

    static void check(boolean ok, String what) {
        if (!ok) throw new AssertionError(what);
    }

    static <E extends Throwable> E fails(Class<E> type, Test t, String what) {
        try {
            t.run();
        } catch (Throwable e) {
            if (type.isInstance(e)) return type.cast(e);
            throw new AssertionError(what + ": expected " + type.getSimpleName() + ", got " + e);
        }
        throw new AssertionError(what + ": expected " + type.getSimpleName() + ", nothing thrown");
    }

    public static void main(String[] args) {
        List<String> failures = new ArrayList<>();
        int passed = 0;
        for (Named t : all()) {
            try {
                t.body().run();
                passed++;
            } catch (Throwable e) {
                failures.add(t.name() + "\n      " + e);
            }
        }
        for (String f : failures) System.out.println("FAIL  " + f);
        System.out.println(passed + " passed, " + failures.size() + " failed");
        System.exit(failures.isEmpty() ? 0 : 1);
    }
}
