package childrenofapocalypse;

import java.nio.ByteBuffer;
import java.util.concurrent.ConcurrentLinkedQueue;
import java.util.concurrent.ExecutorService;
import java.util.concurrent.Executors;
import org.lwjgl.BufferUtils;
import org.lwjgl.opengl.GL11;
import se.krka.kahlua.integration.annotations.LuaMethod;
import zombie.core.Core;
import zombie.core.SpriteRenderer;
import zombie.core.textures.TextureDraw;

/**
 * "Look at this" (COA_Look.lua): a picture of the screen around where the
 * player clicked, for the mind (look_at). Lua asks for it (coaLookCapture)
 * and gets its id at once; the pixels are read on the render thread once
 * the world is drawn and before the UI is (Patches.LookBeforeUI), and
 * become a JPEG on a thread of their own (Pictures). The sidecar fetches it
 * by id (BridgeServer's GET /image).
 *
 * TO VERIFY in the game (Build 42): where the hook sits (see Patches), and
 * that Lua's mouse coordinates are the framebuffer's pixels.
 */
public class LookCapture {
    static final Pictures pictures = new Pictures();

    private record Wanted(long id, int x, int y, int size) {}

    private static final ConcurrentLinkedQueue<Wanted> wanted = new ConcurrentLinkedQueue<>();
    private static final ExecutorService encoder = Executors.newSingleThreadExecutor(r -> {
        Thread t = new Thread(r, "coa-look");
        t.setDaemon(true);
        return t;
    });

    /** Lua: a picture of size x size screen pixels around (x, y). Returns its id. */
    @LuaMethod(name = "coaLookCapture", global = true)
    public static double capture(double x, double y, double size) {
        long id = pictures.open();
        wanted.add(new Wanted(id, (int) x, (int) y, (int) size));
        return id;
    }

    /**
     * Main thread, where the frame's UI starts (Patches.LookBeforeUI). Draw
     * calls are recorded here and run later on the render thread, in order:
     * the reading goes in among them, after the world and before the UI.
     * TO VERIFY in Build 42: SpriteRenderer.drawGeneric and its GenericDrawer.
     */
    public static void beforeUI() {
        if (wanted.isEmpty()) return;
        SpriteRenderer.instance.drawGeneric(new TextureDraw.GenericDrawer() {
            @Override
            public void render() {
                readWanted();
            }
        });
    }

    /** Render thread, the world drawn and the UI not yet: read what is wanted. */
    static void readWanted() {
        for (Wanted w = wanted.poll(); w != null; w = wanted.poll()) read(w); // poll(): null when empty
    }

    private static void read(Wanted w) {
        try {
            int screenWidth = Core.getInstance().getScreenWidth(), screenHeight = Core.getInstance().getScreenHeight();
            Pictures.Crop crop = Pictures.Crop.around(w.x(), w.y(), w.size(), screenWidth, screenHeight);
            ByteBuffer rgba = BufferUtils.createByteBuffer(crop.width() * crop.height() * 4);
            GL11.glReadPixels(crop.x(), crop.glY(screenHeight), crop.width(), crop.height(),
                    GL11.GL_RGBA, GL11.GL_UNSIGNED_BYTE, rgba);
            encoder.submit(() -> {
                try {
                    pictures.done(w.id(), Pictures.jpeg(rgba, crop.width(), crop.height()));
                } catch (Throwable t) {
                    LogOnce.error("look: making the JPEG", t);
                    pictures.failed(w.id(), t);
                }
            });
        } catch (Throwable t) {
            LogOnce.error("look: reading the screen", t);
            pictures.failed(w.id(), t);
        }
    }
}
