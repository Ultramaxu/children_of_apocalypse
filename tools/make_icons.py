"""Draw the sidebar icon for the child panel, in vanilla's sidebar style
(gray with a white outline and a dark edge; the 'On' one coloured), at
every sidebar size. Run: python3 tools/make_icons.py (writes into the mod)."""
from PIL import Image, ImageDraw, ImageFilter

OUT = "ChildrenOfApocalypse/42/media/ui/COA"
SIZES = [48, 64, 80, 96, 128]
SS = 4  # supersampling


def figure(draw, s, fill, edge):
    # A small child: big head, short body, arms down, legs apart. Coordinates
    # on a 128 x 96 canvas, scaled by s.
    def e(x0, y0, x1, y1):
        return [x0 * s, y0 * s, x1 * s, y1 * s]
    w = int(3 * s)
    draw.ellipse(e(48, 8, 80, 40), fill=fill, outline=edge, width=w)                 # head
    draw.rounded_rectangle(e(46, 40, 82, 72), radius=10 * s, fill=fill, outline=edge, width=w)  # body
    draw.rounded_rectangle(e(36, 44, 48, 68), radius=6 * s, fill=fill, outline=edge, width=w)   # left arm
    draw.rounded_rectangle(e(80, 44, 92, 68), radius=6 * s, fill=fill, outline=edge, width=w)   # right arm
    draw.rounded_rectangle(e(50, 68, 62, 90), radius=6 * s, fill=fill, outline=edge, width=w)   # left leg
    draw.rounded_rectangle(e(66, 68, 78, 90), radius=6 * s, fill=fill, outline=edge, width=w)   # right leg


def icon(fill):
    W, H = 128 * SS, 96 * SS
    shape = Image.new("RGBA", (W, H), (0, 0, 0, 0))
    figure(ImageDraw.Draw(shape), SS, fill, (20, 20, 20, 255))
    # White outline around the whole figure, like vanilla's icons.
    alpha = shape.getchannel("A").filter(ImageFilter.MaxFilter(4 * SS + 1))
    outline = Image.new("RGBA", (W, H), (255, 255, 255, 0))
    outline.putalpha(alpha)
    out = Image.alpha_composite(outline, shape)
    return out.resize((128, 96), Image.LANCZOS)


def main():
    off, on = icon((150, 150, 150, 255)), icon((235, 190, 90, 255))
    for size in SIZES:
        dims = (size, int(size * 0.75))
        off.resize(dims, Image.LANCZOS).save(f"{OUT}/Child_Off_{size}.png")
        on.resize(dims, Image.LANCZOS).save(f"{OUT}/Child_On_{size}.png")
    print("wrote", len(SIZES) * 2, "icons to", OUT)


if __name__ == "__main__":
    main()
