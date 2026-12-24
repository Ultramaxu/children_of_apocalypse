package childrenofapocalypse;

import com.sun.net.httpserver.HttpExchange;
import com.sun.net.httpserver.HttpServer;
import java.io.IOException;
import java.io.OutputStream;
import java.net.InetSocketAddress;
import java.nio.charset.StandardCharsets;
import java.util.ArrayDeque;
import java.util.ArrayList;
import java.util.Base64;
import java.util.Deque;
import java.util.List;
import java.util.Optional;
import java.util.UUID;
import java.util.concurrent.ConcurrentLinkedQueue;
import java.util.concurrent.Executors;
import java.util.concurrent.atomic.AtomicBoolean;
import java.util.concurrent.atomic.AtomicInteger;
import java.util.concurrent.atomic.AtomicLong;
import se.krka.kahlua.integration.annotations.LuaMethod;
import se.krka.kahlua.vm.KahluaTable;
import zombie.Lua.LuaManager;

/**
 * The bridge's transport (docs/protocol.md): the game serves, the sidecar
 * polls. Only moves strings: events and commands are JSON text made and read
 * by Lua (COA/app/Bridge.lua). It checks commands against their schema
 * (Commands), and Lua gets what does not fit along with them.
 *
 *   GET  /events?after=N&wait=S  events with id > N; waits up to S seconds
 *                                (max 30) for one. {"session":..,"events":[..]}
 *   POST /commands               one command (JSON); queued for the Lua thread
 *   GET  /status                 {"session":..,"mindOnline":..,"events":..,"queued":..}
 *   GET  /image?id=N&wait=S      a picture for look_at (LookCapture); waits up to S
 *                                seconds (max 10) while it is being taken.
 *                                {"id":N,"media_type":"image/jpeg","data":base64}, or 404
 *
 * 127.0.0.1 only.
 */
public class BridgeServer {
    public static final int PORT = 7124;
    private static final int MAX_EVENTS = 1000;   // oldest dropped beyond this
    private static final int MAX_WAIT_S = 30;
    private static final int MAX_IMAGE_WAIT_S = 10;
    private static final long ONLINE_GRACE_MS = 5000;

    private record Event(long id, String json) {}
    private record Command(String json, long receivedAt, Optional<String> problem) {}

    private static final Object lock = new Object();
    private static final Deque<Event> outbox = new ArrayDeque<>();      // guarded by lock
    private static final ConcurrentLinkedQueue<Command> inbox = new ConcurrentLinkedQueue<>();
    private static volatile String session = UUID.randomUUID().toString();
    private static final AtomicInteger pollsWaiting = new AtomicInteger();
    private static final AtomicLong lastPollEnded = new AtomicLong();
    private static final AtomicBoolean started = new AtomicBoolean(false);

    public static void start() {
        if (!started.compareAndSet(false, true)) return;
        try {
            HttpServer server = HttpServer.create(new InetSocketAddress("127.0.0.1", PORT), 0);
            server.createContext("/events", BridgeServer::handleEvents);
            server.createContext("/commands", BridgeServer::handleCommands);
            server.createContext("/status", BridgeServer::handleStatus);
            server.createContext("/image", BridgeServer::handleImage);
            // Long-polls hold a thread while they wait: never the single default one.
            server.setExecutor(Executors.newFixedThreadPool(4, r -> {
                Thread t = new Thread(r, "coa-bridge");
                t.setDaemon(true);
                return t;
            }));
            server.start();
            System.out.println("[COA-Java] bridge listening on 127.0.0.1:" + PORT);
        } catch (IOException e) {
            started.set(false);
            System.out.println("[COA-Java] bridge failed to start: " + e);
        }
    }

    // Lua side ---------------------------------------------------------------

    /** A new game: a new session, nothing old kept. Returns the session id. */
    @LuaMethod(name = "coaBridgeStart", global = true)
    public static String startSession() {
        synchronized (lock) {
            session = UUID.randomUUID().toString();
            outbox.clear();
            lock.notifyAll();
        }
        inbox.clear();
        return session;
    }

    /** An event from Lua: its id and its JSON text. */
    @LuaMethod(name = "coaBridgePush", global = true)
    public static void push(double id, String json) {
        if (json == null) return; // json can be nil from Lua
        synchronized (lock) {
            outbox.addLast(new Event((long) id, json));
            while (outbox.size() > MAX_EVENTS) outbox.removeFirst();
            lock.notifyAll();
        }
    }

    /**
     * The next command for Lua: { json, age, problem } (age: ms it waited;
     * problem: where it does not fit its schema, not set when it does).
     * Returns nil to Lua when there is none: Lua's "nothing".
     */
    @LuaMethod(name = "coaBridgeNextCommand", global = true)
    public static KahluaTable nextCommand() {
        Optional<Command> c = Optional.ofNullable(inbox.poll()); // poll() gives null when empty
        if (c.isEmpty()) return null;
        KahluaTable t = LuaManager.platform.newTable();
        t.rawset("json", c.get().json());
        t.rawset("age", (double) (System.currentTimeMillis() - c.get().receivedAt()));
        c.get().problem().ifPresent(problem -> t.rawset("problem", problem));
        return t;
    }

    /** Is the sidecar polling (a poll waiting now, or one ended moments ago)? */
    @LuaMethod(name = "coaBridgeMindOnline", global = true)
    public static boolean mindOnline() {
        return pollsWaiting.get() > 0 || System.currentTimeMillis() - lastPollEnded.get() < ONLINE_GRACE_MS;
    }

    // HTTP side ----------------------------------------------------------------

    private static void handleEvents(HttpExchange ex) throws IOException {
        if (!"GET".equals(ex.getRequestMethod())) {
            reply(ex, 405, "{\"error\":\"GET /events?after=N&wait=S\"}");
            return;
        }
        String query = Optional.ofNullable(ex.getRequestURI().getQuery()).orElse(""); // null: no query
        long after = longParam(query, "after", 0);
        long waitMs = Math.min(MAX_WAIT_S, Math.max(0, longParam(query, "wait", 0))) * 1000L;
        pollsWaiting.incrementAndGet();
        try {
            List<String> events = new ArrayList<>();
            String currentSession;
            synchronized (lock) {
                long deadline = System.currentTimeMillis() + waitMs;
                String waitingFor = session;
                while (newerThan(after, events) == 0 && session.equals(waitingFor)) {
                    long left = deadline - System.currentTimeMillis();
                    if (left <= 0) break;
                    try {
                        lock.wait(left);
                    } catch (InterruptedException e) {
                        Thread.currentThread().interrupt();
                        break;
                    }
                }
                currentSession = session;
            }
            reply(ex, 200, "{\"session\":\"" + currentSession + "\",\"events\":[" + String.join(",", events) + "]}");
        } finally {
            pollsWaiting.decrementAndGet();
            lastPollEnded.set(System.currentTimeMillis());
        }
    }

    /** Collect the events with id > after into out (caller holds lock); returns how many. */
    private static int newerThan(long after, List<String> out) {
        out.clear();
        for (Event e : outbox) {
            if (e.id() > after) out.add(e.json());
        }
        return out.size();
    }

    private static void handleCommands(HttpExchange ex) throws IOException {
        if (!"POST".equals(ex.getRequestMethod())) {
            reply(ex, 405, "{\"error\":\"POST one command as JSON\"}");
            return;
        }
        String body = new String(ex.getRequestBody().readAllBytes(), StandardCharsets.UTF_8).trim();
        if (body.isEmpty()) {
            reply(ex, 400, "{\"error\":\"empty body\"}");
            return;
        }
        inbox.add(new Command(body, System.currentTimeMillis(), Commands.problem(body)));
        reply(ex, 202, "{\"queued\":" + inbox.size() + "}");
    }

    private static void handleStatus(HttpExchange ex) throws IOException {
        int events;
        synchronized (lock) {
            events = outbox.size();
        }
        reply(ex, 200, "{\"session\":\"" + session + "\",\"mindOnline\":" + mindOnline()
                + ",\"events\":" + events + ",\"queued\":" + inbox.size() + "}");
    }

    private static void handleImage(HttpExchange ex) throws IOException {
        if (!"GET".equals(ex.getRequestMethod())) {
            reply(ex, 405, "{\"error\":\"GET /image?id=N&wait=S\"}");
            return;
        }
        String query = Optional.ofNullable(ex.getRequestURI().getQuery()).orElse(""); // null: no query
        long id = longParam(query, "id", 0);
        long waitMs = Math.min(MAX_IMAGE_WAIT_S, Math.max(0, longParam(query, "wait", 0))) * 1000L;
        Optional<byte[]> jpeg = LookCapture.pictures.await(id, waitMs);
        if (jpeg.isEmpty()) {
            reply(ex, 404, "{\"error\":\"no image " + id + "\"}");
            return;
        }
        reply(ex, 200, "{\"id\":" + id + ",\"media_type\":\"image/jpeg\",\"data\":\""
                + Base64.getEncoder().encodeToString(jpeg.get()) + "\"}");
    }

    private static long longParam(String query, String name, long fallback) {
        for (String part : query.split("&")) {
            String[] kv = part.split("=", 2);
            if (kv.length == 2 && kv[0].equals(name)) {
                try {
                    return Long.parseLong(kv[1]);
                } catch (NumberFormatException ignored) {
                    return fallback;
                }
            }
        }
        return fallback;
    }

    private static void reply(HttpExchange ex, int status, String json) throws IOException {
        byte[] bytes = json.getBytes(StandardCharsets.UTF_8);
        ex.getResponseHeaders().set("Content-Type", "application/json; charset=utf-8");
        ex.sendResponseHeaders(status, bytes.length);
        try (OutputStream os = ex.getResponseBody()) {
            os.write(bytes);
        }
    }
}
