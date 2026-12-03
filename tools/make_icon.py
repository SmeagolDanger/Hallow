"""Draws Hallow's lamp icon (a holy lantern) and writes it as a 64x64 TGA
in the same format other Forever addons ship (32-bit, uncompressed, top-left).

    python3 tools/make_icon.py [preview_dir]
"""
import math, os, sys
from PIL import Image, ImageDraw, ImageFilter

S = 512                 # draw big, scale down for smooth edges
CX = S // 2
ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))


def lerp(a, b, t):
    return tuple(int(a[i] + (b[i] - a[i]) * t) for i in range(len(a)))


def radial(size, center, stops):
    """Radial gradient. stops: [(radius_fraction, rgb), ...]"""
    img = Image.new("RGB", (size, size))
    px = img.load()
    cx, cy = center
    maxr = math.hypot(size, size) / 2
    for y in range(size):
        for x in range(size):
            t = min(math.hypot(x - cx, y - cy) / maxr, 1)
            for (t0, c0), (t1, c1) in zip(stops, stops[1:]):
                if t <= t1:
                    px[x, y] = lerp(c0, c1, (t - t0) / max(t1 - t0, 1e-6))
                    break
            else:
                px[x, y] = stops[-1][1]
    return img


def glow(size, center, radius, color, strength):
    layer = Image.new("RGBA", (size, size), color + (0,))
    mask = Image.new("L", (size, size), 0)
    d = ImageDraw.Draw(mask)
    cx, cy = center
    d.ellipse([cx - radius, cy - radius, cx + radius, cy + radius], fill=int(255 * strength))
    mask = mask.filter(ImageFilter.GaussianBlur(radius * 0.45))
    layer.putalpha(mask)
    return layer


def rays(size, center, count, color, alpha):
    layer = Image.new("RGBA", (size, size), (0, 0, 0, 0))
    d = ImageDraw.Draw(layer)
    cx, cy = center
    for i in range(count):
        a = (i / count) * 2 * math.pi + math.pi / count
        w = 0.07
        far = size
        pts = [(cx, cy),
               (cx + math.cos(a - w) * far, cy + math.sin(a - w) * far),
               (cx + math.cos(a + w) * far, cy + math.sin(a + w) * far)]
        d.polygon(pts, fill=color + (alpha,))
    return layer.filter(ImageFilter.GaussianBlur(10))


def flame(size, center, h, w):
    """Teardrop flame: white core fading to gold."""
    layer = Image.new("RGBA", (size, size), (0, 0, 0, 0))
    cx, cy = center
    for i, (scale, col) in enumerate([(1.0, (255, 178, 40)), (0.78, (255, 214, 90)),
                                      (0.55, (255, 240, 170)), (0.32, (255, 255, 245))]):
        hh, ww = h * scale, w * scale
        pts = []
        for k in range(64):
            t = k / 63 * 2 * math.pi
            # teardrop: round bottom, pointed top
            x = math.sin(t) * ww / 2 * (1 - 0.55 * (1 + math.cos(t)) / 2) ** 0.5
            y = -math.cos(t) * hh / 2
            if y < 0:
                x *= (1 + y / (hh / 2)) ** 0.7 + 0.15
            pts.append((cx + x, cy + y + hh * 0.08 * (1 - scale)))
        ImageDraw.Draw(layer).polygon(pts, fill=col + (255,))
    return layer.filter(ImageFilter.GaussianBlur(2.5))


def lantern(size):
    gold, dark, light = (232, 181, 74), (70, 46, 12), (255, 232, 160)
    layer = Image.new("RGBA", (size, size), (0, 0, 0, 0))
    d = ImageDraw.Draw(layer)

    def shape(fn, pad=8):
        fn(d, dark, pad)     # outline pass
        fn(d, gold, 0)

    # handle ring
    def handle(dd, col, p):
        dd.ellipse([CX - 40 - p, 70 - p, CX + 40 + p, 150 + p], outline=col, width=18 + p * 2)
    shape(handle)
    # cap
    def cap(dd, col, p):
        dd.polygon([(CX - 62 - p, 128 - p), (CX + 62 + p, 128 - p), (CX + 112 + p, 182 + p), (CX - 112 - p, 182 + p)], fill=col)
        dd.rounded_rectangle([CX - 26 - p, 112 - p, CX + 26 + p, 134 + p], radius=8, fill=col)
    shape(cap)
    # glass
    glass = Image.new("RGBA", (size, size), (0, 0, 0, 0))
    g = ImageDraw.Draw(glass)
    g.rounded_rectangle([CX - 92, 178, CX + 92, 382], radius=16, fill=(120, 64, 20, 190))
    layer = Image.alpha_composite(layer, glass)
    d = ImageDraw.Draw(layer)
    # frame: side posts, top/bottom bands, thin middle bars
    def frame(dd, col, p):
        dd.rounded_rectangle([CX - 108 - p, 172 - p, CX - 84 + p, 390 + p], radius=6, fill=col)
        dd.rounded_rectangle([CX + 84 - p, 172 - p, CX + 108 + p, 390 + p], radius=6, fill=col)
        dd.rectangle([CX - 108 - p, 172 - p, CX + 108 + p, 190 + p], fill=col)
        dd.rectangle([CX - 108 - p, 372 - p, CX + 108 + p, 390 + p], fill=col)
    shape(frame)
    # base
    def base(dd, col, p):
        dd.polygon([(CX - 112 - p, 388 - p), (CX + 112 + p, 388 - p), (CX + 80 + p, 432 + p), (CX - 80 - p, 432 + p)], fill=col)
        dd.rounded_rectangle([CX - 96 - p, 428 - p, CX + 96 + p, 448 + p], radius=8, fill=col)
    shape(base)
    # highlights on the left edges
    d.rectangle([CX - 104, 176, CX - 98, 386], fill=light)
    d.line([(CX - 58, 132), (CX - 100, 178)], fill=light, width=6)
    d.rectangle([CX - 92, 392, CX + 60, 398], fill=light)
    return layer


def build():
    bg = radial(S, (CX, 290), [(0.0, (64, 48, 30)), (0.22, (38, 44, 104)), (0.6, (20, 24, 64)), (1.0, (8, 9, 26))])
    img = bg.convert("RGBA")
    img = Image.alpha_composite(img, rays(S, (CX, 285), 12, (255, 214, 130), 60))
    img = Image.alpha_composite(img, glow(S, (CX, 285), 190, (255, 190, 80), 0.45))
    img = Image.alpha_composite(img, lantern(S))
    img = Image.alpha_composite(img, glow(S, (CX, 292), 80, (255, 230, 150), 0.9))
    img = Image.alpha_composite(img, flame(S, (CX, 292), 150, 78))
    # soft vignette
    vig = Image.new("L", (S, S), 0)
    ImageDraw.Draw(vig).rectangle([0, 0, S, S], outline=170, width=28)
    vig = vig.filter(ImageFilter.GaussianBlur(26))
    dark = Image.new("RGBA", (S, S), (0, 0, 0, 255))
    dark.putalpha(vig)
    img = Image.alpha_composite(img, dark)
    return img


def gear():
    """Small settings gear: light grey with a dark rim, transparent background."""
    n = 256
    img = Image.new("RGBA", (n, n), (0, 0, 0, 0))

    def draw(col, grow):
        layer = Image.new("RGBA", (n, n), (0, 0, 0, 0))
        d = ImageDraw.Draw(layer)
        c, r_out, r_in, teeth = n / 2, 92 + grow, 70 + grow, 8
        for i in range(teeth):
            a = i / teeth * 2 * math.pi
            w = 0.2
            pts = [(c + math.cos(a + s_) * r, c + math.sin(a + s_) * r)
                   for s_, r in ((-w, r_in), (-w * 0.7, r_out + 18), (w * 0.7, r_out + 18), (w, r_in))]
            d.polygon(pts, fill=col)
        d.ellipse([c - r_out, c - r_out, c + r_out, c + r_out], fill=col)
        hole = 34 - grow
        d.ellipse([c - hole, c - hole, c + hole, c + hole], fill=(0, 0, 0, 0))
        return layer

    img = Image.alpha_composite(img, draw((20, 20, 20, 255), 10))
    img = Image.alpha_composite(img, draw((225, 225, 230, 255), 0))
    return img.resize((32, 32), Image.LANCZOS)


def main():
    g = gear()
    g.save(os.path.join(ROOT, "Media", "Gear.tga"), orientation=1, compression=None)
    big = build()
    icon = big.resize((64, 64), Image.LANCZOS).filter(ImageFilter.UnsharpMask(radius=1, percent=60, threshold=2))
    out = os.path.join(ROOT, "Media", "Lamp.tga")
    icon.save(out, orientation=1, compression=None)
    print("wrote", out)
    logo = os.path.join(ROOT, "docs", "logo.png")      # for the Wago / CurseForge project page
    os.makedirs(os.path.dirname(logo), exist_ok=True)
    big.convert("RGB").save(logo)
    print("wrote", logo)
    if len(sys.argv) > 1:
        prev = sys.argv[1]
        os.makedirs(prev, exist_ok=True)
        # what it looks like at the lamp's in-game size (36px, 8% edge crop) and zoomed for inspection
        crop = icon.crop((5, 5, 59, 59))
        sheet = Image.new("RGBA", (420, 150), (24, 24, 28, 255))
        sheet.paste(icon.resize((128, 128), Image.NEAREST), (10, 11))
        sheet.paste(crop.resize((36, 36), Image.LANCZOS), (160, 57))
        grey = crop.resize((36, 36), Image.LANCZOS).convert("LA").convert("RGBA")
        sheet.paste(grey, (210, 57))
        sheet.paste(crop.resize((24, 24), Image.LANCZOS), (260, 63))
        sheet.paste(big.resize((128, 128), Image.LANCZOS), (290, 11))
        sheet.alpha_composite(g.resize((16, 16), Image.LANCZOS), (165, 120))
        sheet.alpha_composite(g.resize((64, 64), Image.NEAREST), (200, 90 - 8))
        sheet.save(os.path.join(prev, "lamp-preview.png"))
        print("preview", os.path.join(prev, "lamp-preview.png"))


if __name__ == "__main__":
    main()
