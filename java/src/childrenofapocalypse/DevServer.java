package childrenofapocalypse;

import com.sun.net.httpserver.HttpExchange;
import com.sun.net.httpserver.HttpServer;
import java.io.File;
import java.io.IOException;
import java.io.OutputStream;
import java.net.InetSocketAddress;
import java.nio.charset.StandardCharsets;
import java.util.ArrayDeque;
import java.util.Deque;
import java.util.Optional;
import java.util.concurrent.CompletableFuture;
import java.util.concurrent.ConcurrentLinkedQueue;
import java.util.concurrent.TimeUnit;
import java.util.concurrent.TimeoutException;
import java.util.concurrent.atomic.AtomicBoolean;
import se.krka.kahlua.integration.annotations.LuaMethod;

/**
 * Dev only: POST Lua to http://127.0.0.1:7123/lua and get the result back.
 * The code runs on the game's Lua thread (COA_Dev.lua polls on every tick),
 * never on the HTTP thread. Starts only if ~/Zomboid/coa_dev_server exists.
 */
public class DevServer {
    public static final int PORT = 7123;
    private static final ConcurrentLinkedQueue<Task> queue = new ConcurrentLinkedQueue<>();
    /** Handed to Lua by coaDevNext, waiting for coaDevDone. Lua thread only. */
    private static final Deque<Task> inFlight = new ArrayDeque<>();
    private static final AtomicBoolean started = new AtomicBoolean(false);

    private static final class Task {
        final String code;
        final CompletableFuture<String> result = new CompletableFuture<>();
        Task(String code) { this.code = code; }
    }

    public static void startIfEnabled() {
        File flag = new File(System.getProperty("user.home"), "Zomboid/coa_dev_server");
        if (!flag.exists()) {
            System.out.println("[COA-Java] dev server off (no " + flag + ")");
            return;
        }
        if (!started.compareAndSet(false, true)) return;
        try {
            HttpServer server = HttpServer.create(new InetSocketAddress("127.0.0.1", PORT), 0);
            server.createContext("/lua", DevServer::handleLua);
            server.setExecutor(null); // JDK API: null means the default executor
            server.start();
            System.out.println("[COA-Java] dev server listening on 127.0.0.1:" + PORT);
        } catch (IOException e) {
            started.set(false);
            System.out.println("[COA-Java] dev server failed to start: " + e);
        }
    }

    private static void handleLua(HttpExchange ex) throws IOException {
        String reply;
        int status = 200;
        if (!"POST".equals(ex.getRequestMethod())) {
            status = 405;
            reply = "POST Lua code to /lua\n";
        } else {
            String code = new String(ex.getRequestBody().readAllBytes(), StandardCharsets.UTF_8);
            Task task = new Task(code);
            queue.add(task);
            try {
                reply = task.result.get(10, TimeUnit.SECONDS) + "\n";
            } catch (TimeoutException e) {
                queue.remove(task);
                status = 504;
                reply = "timeout: no Lua tick in 10 s (is a game loaded and unpaused?)\n";
            } catch (Exception e) {
                status = 500;
                reply = "error: " + e + "\n";
            }
        }
        byte[] bytes = reply.getBytes(StandardCharsets.UTF_8);
        ex.getResponseHeaders().set("Content-Type", "text/plain; charset=utf-8");
        ex.sendResponseHeaders(status, bytes.length);
        try (OutputStream os = ex.getResponseBody()) { os.write(bytes); }
    }

    /** Lua thread: the next code to run. Returns nil to Lua when there is none: Lua's "nothing". */
    @LuaMethod(name = "coaDevNext", global = true)
    public static String coaDevNext() {
        Optional<Task> task = Optional.ofNullable(queue.poll()); // poll() gives null when empty
        task.ifPresent(inFlight::push);
        return task.map(t -> t.code).orElse(null);
    }

    /** Lua thread: the result of the code coaDevNext returned last. */
    @LuaMethod(name = "coaDevDone", global = true)
    public static void coaDevDone(String result) {
        if (!inFlight.isEmpty()) inFlight.pop().result.complete(result);
    }
}
