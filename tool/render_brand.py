"""Render Agysha's original master mark into committed platform assets.

Requires Pillow. Run from any directory.
"""
from pathlib import Path

from PIL import Image, ImageChops, ImageDraw, ImageFilter, ImageOps

ROOT = Path(__file__).absolute().parent.parent
SOURCE = ROOT / "design/brand/agysha-clay.png"
RES = ROOT / "android/app/src/main/res"
SIZE = 1254
BACKGROUND = (0, 0, 0, 255)


def raster_layers():
    with Image.open(SOURCE) as image:
        full = ImageOps.grayscale(image).resize((SIZE, SIZE), Image.Resampling.LANCZOS).convert("RGBA")
    # The white object is separated by luma from its dark ground. Keep an
    # anti-aliased edge so the Android mask and themed icon are not jagged.
    def white_clay_alpha(luma):
        return min(255, max(0, round((luma - 53) * 255 / 45)))

    alpha = full.convert("L").point(white_clay_alpha).filter(ImageFilter.GaussianBlur(0.42))
    mark = full.copy()
    mark.putalpha(alpha)
    mono = Image.new("RGBA", full.size, "#ffffff")
    mono.putalpha(alpha)
    return mark, mono, full


def tile(mark, shape="square"):
    image = Image.new("RGBA", (SIZE, SIZE), BACKGROUND)
    image.alpha_composite(mark)
    if shape != "square":
        # Supersample the coverage of the rounded edge; resample the art
        # independently so the pressed shapes in the dark backdrop stay crisp.
        scale = 4
        side = SIZE * scale
        high_res_alpha = Image.new("L", (side, side))
        draw = ImageDraw.Draw(high_res_alpha)
        box = (0, 0, side - 1, side - 1)
        if shape == "round":
            draw.ellipse(box, fill=255)
        else:
            draw.rounded_rectangle(box, radius=round(side * 0.215), fill=255)
        alpha = high_res_alpha.resize(image.size, Image.Resampling.LANCZOS)
        image.putalpha(ImageChops.multiply(alpha, image.getchannel("A")))
    return image


def adaptive(mark):
    # Keep the entire clay mark inside small circular launcher masks.
    scaled_size = round(SIZE * 0.88)
    canvas = Image.new("RGBA", (SIZE, SIZE))
    origin = (SIZE - scaled_size) // 2
    canvas.alpha_composite(
        mark.resize((scaled_size, scaled_size), Image.Resampling.LANCZOS),
        (origin, origin),
    )
    return canvas



def save(image, target, dim=SIZE, *, opaque=False):
    scaled = image.resize((dim, dim), Image.Resampling.LANCZOS)
    if opaque:
        scaled = scaled.convert("RGB")
    scaled.save(target, optimize=True)


def main():
    mark, mono, full = raster_layers()
    square, rounded, circle = (tile(full, x) for x in ("square", "rounded", "round"))
    save(rounded, ROOT / "assets/agysha.png")
    save(square, ROOT / "assets/agysha_art.png", opaque=True)
    save(rounded, RES / "drawable-nodpi/ic_notification_large.png", 216)
    save(adaptive(mark), RES / "drawable/ic_launcher_foreground.png", 432)
    save(adaptive(mono), RES / "drawable/ic_launcher_monochrome.png", 432)
    for density, dimension in zip(("mdpi", "hdpi", "xhdpi", "xxhdpi", "xxxhdpi"), (48, 72, 96, 144, 192)):
        folder = RES / f"mipmap-{density}"
        save(rounded, folder / "ic_launcher.png", dimension)
        save(circle, folder / "ic_launcher_round.png", dimension)
    for icon in (ROOT / "fastlane/metadata/android").glob("*/images/icon.png"):
        save(rounded, icon, 512)
    for icon in (ROOT / "ios/Runner/Assets.xcassets/AppIcon.appiconset").glob("Icon-App-*.png"):
        with Image.open(icon) as previous:
            dimension = previous.width
        save(square, icon, dimension, opaque=True)
    for dimension in (192, 512):
        save(rounded, ROOT / f"web/icons/Icon-{dimension}.png", dimension)
        save(square, ROOT / f"web/icons/Icon-maskable-{dimension}.png", dimension, opaque=True)
    if (ROOT / "web/favicon.png").exists():
        save(rounded, ROOT / "web/favicon.png", 32)
    rounded.save(ROOT / "windows/runner/resources/app_icon.ico", sizes=[(i, i) for i in (16, 24, 32, 48, 64, 128, 256)])


if __name__ == "__main__":
    main()
