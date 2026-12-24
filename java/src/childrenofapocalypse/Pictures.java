package childrenofapocalypse;

import java.awt.image.BufferedImage;
import java.io.ByteArrayOutputStream;
import java.io.IOException;
import java.nio.ByteBuffer;
import java.util.LinkedHashMap;
import java.util.Map;
import java.util.Optional;
import java.util.concurrent.CompletableFuture;
import java.util.concurrent.ExecutionException;
import java.util.concurrent.TimeUnit;
import java.util.concurrent.TimeoutException;
import javax.imageio.ImageIO;

/**
 * The pictures of what the player points at (pure: no game). LookCapture
 * reads the pixels on the render thread; they become a JPEG here, and wait
 * by id for the sidecar (BridgeServer's GET /image). Only the last KEEP are
 * kept: the mind fetches one within seconds of its look_at.
 */
final class Pictures {
    static final int KEEP = 8;

    /** The part of the screen to read: x, y from the top left, in screen pixels. */
    record Crop(int x, int y, int width, int height) {
        /**
         * size x size around (cx, cy), moved to stay on a screen that big,
         * and cut down to it when the screen is smaller.
         */
        static Crop around(int cx, int cy, int size, int screenWidth, int screenHeight) {
            int w = Math.min(size, screenWidth), h = Math.min(size, screenHeight);
            int x = Math.max(0, Math.min(screenWidth - w, cx - w / 2));
            int y = Math.max(0, Math.min(screenHeight - h, cy - h / 2));
            return new Crop(x, y, w, h);
        }

        /** Its first row as OpenGL counts rows: from the bottom. */
        int glY(int screenHeight) {
            return screenHeight - y - height;
        }
    }

    private long lastId = 0;
    private final Map<Long, CompletableFuture<byte[]>> byId = new LinkedHashMap<>() {
        @Override
        protected boolean removeEldestEntry(Map.Entry<Long, CompletableFuture<byte[]>> eldest) {
            return size() > KEEP;
        }
    };

    /** A picture to come: its id. */
    synchronized long open() {
        lastId++;
        byId.put(lastId, new CompletableFuture<>());
        return lastId;
    }

    synchronized void done(long id, byte[] jpeg) {
        Optional.ofNullable(byId.get(id)).ifPresent(f -> f.complete(jpeg)); // get(): null when long gone
    }

    synchronized void failed(long id, Throwable why) {
        Optional.ofNullable(byId.get(id)).ifPresent(f -> f.completeExceptionally(why));
    }

    /** The JPEG, waiting up to waitMs for it; empty if there is none (unknown, failed, or not in time). */
    Optional<byte[]> await(long id, long waitMs) {
        Optional<CompletableFuture<byte[]>> f;
        synchronized (this) {
            f = Optional.ofNullable(byId.get(id));
        }
        if (f.isEmpty()) return Optional.empty();
        try {
            return Optional.of(f.get().get(waitMs, TimeUnit.MILLISECONDS));
        } catch (TimeoutException | ExecutionException e) {
            return Optional.empty();
        } catch (InterruptedException e) {
            Thread.currentThread().interrupt();
            return Optional.empty();
        }
    }

    /**
     * RGBA pixels as glReadPixels gives them (rows from the bottom up) to a
     * JPEG the right way up.
     */
    static byte[] jpeg(ByteBuffer rgba, int width, int height) throws IOException {
        BufferedImage image = new BufferedImage(width, height, BufferedImage.TYPE_INT_RGB);
        for (int row = 0; row < height; row++) {
            int y = height - 1 - row;
            for (int x = 0; x < width; x++) {
                int i = (row * width + x) * 4;
                int r = rgba.get(i) & 0xff, g = rgba.get(i + 1) & 0xff, b = rgba.get(i + 2) & 0xff;
                image.setRGB(x, y, (r << 16) | (g << 8) | b);
            }
        }
        ByteArrayOutputStream out = new ByteArrayOutputStream();
        if (!ImageIO.write(image, "jpg", out)) throw new IOException("no JPEG writer");
        return out.toByteArray();
    }
}
