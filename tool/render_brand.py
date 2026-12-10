"""Render Agysha's original master mark into committed platform assets.

Requires Pillow and ffmpeg with the librsvg decoder. Run from any directory.
"""
from io import BytesIO
from pathlib import Path
import subprocess
from tempfile import TemporaryDirectory
import xml.etree.ElementTree as ET

from PIL import Image, ImageChops, ImageDraw

ROOT = Path(__file__).absolute().parent.parent
SVG = ROOT / "design/brand/agysha-mark.svg"
RES = ROOT / "android/app/src/main/res"
SIZE = 2048
BACKGROUND = (0, 0, 0, 255)
S = "{http://www.w3.org/2000/svg}"
ET.register_namespace("", S[1:-1])
ET.register_namespace("xlink", "http://www.w3.org/1999/xlink")


def raster(monochrome=False, full=False):
    source = ET.parse(SVG).getroot()
    source.set("width", str(SIZE))
    source.set("height", str(SIZE))
    for layer in list(source.findall(f"{S}g")):
        name = layer.get("id")
        keep = name == "mono" if monochrome else name == "mark" or (full and name == "background")
        if not keep:
            source.remove(layer)
        elif name == "mono":
            layer.attrib.pop("display", None)
    with TemporaryDirectory() as directory:
        input_svg = Path(directory) / "mark.svg"
        ET.ElementTree(source).write(input_svg, encoding="utf-8")
        result = subprocess.run(
            ["ffmpeg", "-v", "error", "-i", str(input_svg), "-frames:v", "1",
             "-f", "image2pipe", "-vcodec", "png", "-"],
            stdout=subprocess.PIPE, check=True,
        )
    return Image.open(BytesIO(result.stdout)).convert("RGBA")


def tile(mark, shape="square"):
    image = Image.new("RGBA", (SIZE, SIZE), BACKGROUND)
    image.alpha_composite(mark)
    if shape != "square":
        alpha = Image.new("L", image.size)
        draw = ImageDraw.Draw(alpha)
        if shape == "round":
            draw.ellipse((0, 0, SIZE - 1, SIZE - 1), fill=255)
        else:
            draw.rounded_rectangle((0, 0, SIZE - 1, SIZE - 1), radius=round(SIZE * 0.235), fill=255)
        image.putalpha(ImageChops.multiply(alpha, image.getchannel("A")))
    return image


def adaptive(mark):
    # Keep the entire mark inside small circular launcher masks.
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
    mark = raster()
    mono = raster(monochrome=True)
    full = raster(full=True)
    square, rounded, circle = (tile(full, x) for x in ("square", "rounded", "round"))
    save(rounded, ROOT / "assets/agysha.png", 1024)
    save(square, ROOT / "assets/agysha_art.png", 1024, opaque=True)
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
