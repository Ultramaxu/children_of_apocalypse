import java.io.IOException;
import java.nio.charset.StandardCharsets;
import java.nio.file.Files;
import java.nio.file.Path;
import se.krka.kahlua.j2se.J2SEPlatform;
import se.krka.kahlua.luaj.compiler.LuaCompiler;
import se.krka.kahlua.vm.ChunkOrigin;
import se.krka.kahlua.vm.JavaFunction;
import se.krka.kahlua.vm.KahluaTable;
import se.krka.kahlua.vm.KahluaThread;

/**
 * Runs tests/run.lua on the game's Lua engine (tools/kahlua.sh). Files are loaded
 * the way the game does (LuaManager.RunLuaInternal): how text is read, and what
 * errors say, depend on it. What the specs need and the engine lacks (require,
 * io) is in prelude.lua, on the functions here.
 */
public final class Specs {
    private final Path root;
    private final KahluaTable env;
    private final KahluaThread thread;

    private Specs(Path root) {
        this.root = root;
        J2SEPlatform platform = new J2SEPlatform();
        env = platform.newEnvironment();
        thread = new KahluaThread(System.out, platform, env);
        env.rawset("runFile", (JavaFunction) (frame, n) -> frame.push(run((String) frame.get(0))));
        env.rawset("fileExists", (JavaFunction) (frame, n) -> frame.push(Files.isRegularFile(path(frame.get(0)))));
        env.rawset("fileText", (JavaFunction) (frame, n) -> frame.push(text(path(frame.get(0)))));
        env.rawset("specFiles", (JavaFunction) (frame, n) -> frame.push(specFiles()));
        env.rawset("random", (JavaFunction) (frame, n) -> frame.push(Math.random()));
        env.rawset("exit", (JavaFunction) (frame, n) -> {
            System.out.flush();
            System.exit(((Double) frame.get(0)).intValue());
            return 0;
        });
    }

    public static void main(String[] args) {
        Specs specs = new Specs(Path.of(args[0]));
        specs.run("tools/kahlua/prelude.lua");
        specs.run("tests/run.lua");
    }

    private Path path(Object name) {
        return root.resolve((String) name);
    }

    /** What the file returns: null (the engine's nil) when nothing. */
    private Object run(String name) {
        try (var reader = Files.newBufferedReader(path(name), StandardCharsets.UTF_8)) {
            var origin = new ChunkOrigin(name, name, "ChildrenOfApocalypse");
            return thread.call(LuaCompiler.loadis(reader, name, env, origin), new Object[0]);
        } catch (IOException e) {
            throw new RuntimeException("can't load " + name + ": " + e, e);
        }
    }

    private static String text(Path file) {
        try {
            return Files.readString(file);
        } catch (IOException e) {
            throw new RuntimeException("can't read " + file + ": " + e, e);
        }
    }

    /** The spec files, one a line, as run.lua's "ls" gives them. */
    private String specFiles() {
        try (var files = Files.list(root.resolve("tests"))) {
            return String.join("\n", files.map(f -> "tests/" + f.getFileName()).filter(f -> f.endsWith("_test.lua")).sorted().toList());
        } catch (IOException e) {
            throw new RuntimeException("can't list the specs: " + e, e);
        }
    }
}
