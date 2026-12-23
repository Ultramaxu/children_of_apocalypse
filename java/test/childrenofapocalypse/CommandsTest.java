package childrenofapocalypse;

import static childrenofapocalypse.TestMain.*;

import java.nio.file.Files;
import java.nio.file.Path;
import java.util.List;
import java.util.Optional;

/** What the mind sends, checked before Lua gets it. */
class CommandsTest {
    /** Made by the sidecar's tests: a command of every kind (tests/protocol_test.lua applies them). */
    static final Path EXAMPLES = Path.of("../sidecar/tests/examples/commands.jsonl");

    static String command(String action, String args) {
        return "{\"session\":\"s1\",\"id\":1,\"action\":\"" + action + "\",\"args\":" + args + "}";
    }

    static void register() {
        test("commands: everything the mind sends fits", () -> {
            List<String> all = Files.readAllLines(EXAMPLES);
            check(all.size() > 10, "examples");
            for (String json : all) eq(Commands.problem(json), Optional.empty(), json);
        });
        test("commands: one that does not fit, and where", () -> {
            eq(Commands.problem(command("say", "{\"text\":5}")).orElseThrow(),
                    "$.args.text: Value is [integer] but should be [string]", "not text");
            eq(Commands.problem(command("goto", "{\"x\":1,\"z\":0}")).orElseThrow(),
                    "$.args: Object does not have some of the required properties [y]", "no y");
            check(Commands.problem("{\"id\":1,\"action\":\"follow\",\"args\":{}}").isPresent(), "no session");
        });
        test("commands: what is not a JSON object does not fit", () -> {
            check(Commands.problem("{\"id\":").orElseThrow().startsWith("$: not a JSON object: "), "cut short");
            check(Commands.problem("[1]").isPresent(), "a list");
        });
        test("commands: a newer sidecar's fields and actions pass (Lua says it has no such action)", () -> {
            eq(Commands.problem(command("say", "{\"text\":\"Hi\",\"mood\":\"sad\"}")), Optional.empty(), "a new field");
            eq(Commands.problem(command("fly", "{\"high\":true}")), Optional.empty(), "a new action");
        });
    }
}
