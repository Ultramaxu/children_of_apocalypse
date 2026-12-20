package childrenofapocalypse;

import java.util.stream.Stream;
import org.junit.jupiter.api.DynamicTest;
import org.junit.jupiter.api.TestFactory;

/**
 * The mod's tests (TestMain) as JUnit tests, for Pitest only (tools/pitest.sh).
 * Not part of the mod or of java/build.sh test, which stay framework-free.
 */
class PitestTests {
    @TestFactory
    Stream<DynamicTest> all() {
        return TestMain.all().stream().map(t -> DynamicTest.dynamicTest(t.name(), () -> t.body().run()));
    }
}
