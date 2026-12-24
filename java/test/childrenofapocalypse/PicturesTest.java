package childrenofapocalypse;

import static childrenofapocalypse.TestMain.*;

import java.awt.image.BufferedImage;
import java.io.ByteArrayInputStream;
import java.nio.ByteBuffer;
import java.util.Optional;
import javax.imageio.ImageIO;

/** The pictures of what the player points at: where on the screen, kept by id, the right way up. */
class PicturesTest {
    static void register() {
        test("pictures: the crop is centred on the click", () -> {
            eq(Pictures.Crop.around(1000, 500, 800, 1920, 1080), new Pictures.Crop(600, 100, 800, 800), "centred");
        });
        test("pictures: near an edge it moves to stay on the screen", () -> {
            eq(Pictures.Crop.around(10, 10, 800, 1920, 1080), new Pictures.Crop(0, 0, 800, 800), "top left");
            eq(Pictures.Crop.around(1910, 1070, 800, 1920, 1080), new Pictures.Crop(1120, 280, 800, 800), "bottom right");
        });
        test("pictures: a screen smaller than the crop: all of it", () -> {
            eq(Pictures.Crop.around(300, 200, 800, 640, 480), new Pictures.Crop(0, 0, 640, 480), "the screen");
        });
        test("pictures: OpenGL counts rows from the bottom", () -> {
            eq(new Pictures.Crop(600, 100, 800, 800).glY(1080), 180, "bottom of the crop, from the bottom");
        });
        test("pictures: kept by id until done, then given", () -> {
            Pictures p = new Pictures();
            long id = p.open();
            eq(p.await(id, 0).isPresent(), false, "not yet");
            p.done(id, new byte[] {1, 2});
            eq(p.await(id, 0).map(b -> b.length), Optional.of(2), "done");
            eq(p.await(id + 1, 0), Optional.empty(), "no such picture");
        });
        test("pictures: a failed one is none", () -> {
            Pictures p = new Pictures();
            long id = p.open();
            p.failed(id, new IllegalStateException("no GL"));
            eq(p.await(id, 1000), Optional.empty(), "none, without waiting");
        });
        test("pictures: only the last few are kept", () -> {
            Pictures p = new Pictures();
            long first = p.open();
            p.done(first, new byte[] {1});
            for (int i = 0; i < Pictures.KEEP; i++) p.done(p.open(), new byte[] {2});
            eq(p.await(first, 0), Optional.empty(), "the oldest is gone");
            eq(p.await(first + Pictures.KEEP, 0).isPresent(), true, "the last is there");
        });
        test("pictures: the JPEG is the right way up (GL rows come bottom first)", () -> {
            int size = 16; // JPEG blurs colour over 2x2 pixels: big enough to tell top from bottom
            ByteBuffer rgba = ByteBuffer.allocate(size * size * 4);
            for (int row = 0; row < size; row++) {
                byte[] rgb = row < size / 2 ? new byte[] {(byte) 255, 0, 0} : new byte[] {0, 0, (byte) 255};
                for (int x = 0; x < size; x++) rgba.put(rgb).put((byte) 255); // bottom half red, top half blue
            }
            BufferedImage image = ImageIO.read(new ByteArrayInputStream(Pictures.jpeg(rgba, size, size)));
            eq(image.getWidth() + "x" + image.getHeight(), size + "x" + size, "size");
            int top = image.getRGB(0, 0), bottom = image.getRGB(0, size - 1);
            eq((top & 0xff) > 128 && ((top >> 16) & 0xff) < 128, true, "blue on top");
            eq(((bottom >> 16) & 0xff) > 128 && (bottom & 0xff) < 128, true, "red at the bottom");
        });
    }
}
