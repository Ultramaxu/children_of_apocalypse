package childrenofapocalypse;

import static childrenofapocalypse.TestMain.*;

import java.util.List;
import java.util.Optional;

/** What a save keeps when a body could not be rebuilt, or could not be saved. */
class KeptBodiesTest {
    private static final NpcFile.Body FIRST = NpcFileTest.body(1f, (byte) 1);
    private static final NpcFile.Body SECOND = NpcFileTest.body(2f, (byte) 2);

    static void register() {
        test("kept bodies: one that could not be rebuilt stays for the next save", () -> {
            KeptBodies<String> kept = new KeptBodies<>();
            eq(kept.unbuilt(), List.of(), "none at first");
            kept.notBuilt(FIRST);
            eq(kept.unbuilt(), List.of(FIRST), "kept");
            eq(kept.unbuilt(), List.of(FIRST), "and for the save after that");
        });
        test("kept bodies: a body saved now is what goes in the file", () -> {
            KeptBodies<String> kept = new KeptBodies<>();
            kept.good("Theo", FIRST);
            eq(kept.latest("Theo", Optional.of(SECOND)), Optional.of(SECOND), "the new one");
        });
        test("kept bodies: saving fails: the last good copy goes in the file", () -> {
            KeptBodies<String> kept = new KeptBodies<>();
            kept.good("Theo", FIRST);
            eq(kept.latest("Theo", Optional.empty()), Optional.of(FIRST), "as loaded");
            kept.latest("Theo", Optional.of(SECOND));
            eq(kept.latest("Theo", Optional.empty()), Optional.of(SECOND), "as last saved");
        });
        test("kept bodies: never saved before, and saving fails: nothing to keep", () -> {
            KeptBodies<String> kept = new KeptBodies<>();
            kept.good("Theo", FIRST);
            eq(kept.latest("Maya", Optional.empty()), Optional.empty(), "not another child's");
        });
        test("kept bodies: another game starts with none", () -> {
            KeptBodies<String> kept = new KeptBodies<>();
            kept.notBuilt(FIRST);
            kept.good("Theo", FIRST);
            kept.clear();
            eq(kept.unbuilt(), List.of(), "unbuilt");
            eq(kept.latest("Theo", Optional.empty()), Optional.empty(), "last good");
        });
    }
}
