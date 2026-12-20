"""Trusted Animate Shots scene adapter. Only the native lens reads the shader."""
import atexit
from functools import lru_cache
import subprocess

from PIL import Image, ImageDraw, ImageFilter, ImageFont


@lru_cache(maxsize=1)
def lens(width, height, source, look, count):
    return Camera(width, height, source, look, count)


class Camera:
    def __init__(self, width, height, source, look, count):
        self.width, self.height = width, height
        self.process = subprocess.Popen(
            ["./DanruLens", str(width), str(height), source, look, str(count)],
            stdin=subprocess.PIPE, stdout=subprocess.PIPE)
        self.close_at_exit = atexit.register(self.close)

    def close(self):
        if self.process.stdin and not self.process.stdin.closed:
            self.process.stdin.close()
            self.process.wait()
            self.process.stdout.close()
            atexit.unregister(self.close_at_exit)

    def frame(self, t, samples):
        self.process.stdin.write(f"{t} {samples}\n".encode("ascii"))
        self.process.stdin.flush()
        data = self.process.stdout.read(self.width * self.height * 4)
        if len(data) != self.width * self.height * 4:
            raise RuntimeError("Metal render interrupted")
        return Image.frombytes("RGBA", (self.width, self.height), data).convert("RGB")


@lru_cache(maxsize=64)
def font(px, latin):
    candidates = ["Avenir Next.ttc", "Helvetica.ttc"] if latin else ["STHeiti Light.ttc", "Hiragino Sans GB.ttc"]
    for name in candidates:
        try:
            return ImageFont.truetype("/System/Library/Fonts/" + name, px,
                                      index=7 if name.startswith("Avenir") else int(name.startswith("STHeiti")))
        except OSError:
            continue
    return ImageFont.load_default(size=px)


@lru_cache(maxsize=64)
def label(w, h, text, scale, title):
    size = round(min(w, h * 1.45) * scale)
    latin = text.isascii()
    while True:
        face = font(size, latin)
        widths = [face.getlength(c) for c in text]
        spacing = size * (.38 if title else .043)
        length = sum(widths) + spacing * (len(text) - 1)
        if length < w * .89 or size <= 8:
            break
        size = max(8, int(size * w * .86 / length))
    x = (w - length) * .5
    mask = Image.new("L", (w, 3 * size))
    pen = ImageDraw.Draw(mask)
    for char, width in zip(text, widths):
        pen.text((x, 1.5 * size), char, anchor="lm", font=face, fill=255)
        x += width + spacing
    shadow = mask.filter(ImageFilter.MaxFilter(max(3, 2 * round(size * .06) + 1)))
    return mask, shadow.filter(ImageFilter.GaussianBlur(size * .095))


def subtitle(image, text, pos, alpha, title=False):
    if not text:
        return
    mask, shade = label(*image.size, text, .079 if title else .025, title)
    here = (0, round(image.height * pos - mask.height / 2))
    image.paste((2, 3, 5), here, shade.point(lambda a: a * alpha * .84))
    image.paste((228, 233, 237), here, mask.point(lambda a: a * alpha))


def render(f):
    p = f.p
    if p.get("rig") == "title":
        image = Image.new("RGB", (f.w, f.h), (3, 5, 8))
        alpha = min(1., .14 + f.t * 8, .18 + (1 - f.u) * 8.)
        subtitle(image, p["text"], .456 if p.get("subtitle") else .5, alpha, True)
        subtitle(image, p.get("subtitle"), .578, alpha)
    else:
        cam = lens(f.w, f.h, p["file"], p["look"], f.n)
        image = cam.frame(f.t, p["samples"] if max(f.w, f.h) > 800 else 3)
        if f.i + 1 == f.n:
            cam.close()
            lens.cache_clear()
    for line in p.get("captions", []):
        if line["start"] <= f.t < line["end"]:
            alpha = min(1., (f.t - line["start"]) * 7., (line["end"] - f.t) * 7.)
            subtitle(image, line["text"], .846, alpha)
    return image
