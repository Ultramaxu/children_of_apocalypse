package childrenofapocalypse;

import java.util.ArrayList;
import java.util.List;

/** A small test runner (no framework in the mod): java/build.sh test */
public class TestMain {
    interface Test { void run() throws Exception; }

    private static final List<String> failures = new ArrayList<>();
    private static int passed = 0;

    static void test(String name, Test t) {
        try {
            t.run();
            passed++;
        } catch (Throwable e) {
            failures.add(name + "\n      " + e);
        }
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
        RecordsTest.run();
        NpcFileTest.run();
        for (String f : failures) System.out.println("FAIL  " + f);
        System.out.println(passed + " passed, " + failures.size() + " failed");
        System.exit(failures.isEmpty() ? 0 : 1);
    }
}
