"""Icônes de la version web, tirées de celle de l'app (assets/icon).

Usage, depuis parking-app/app : python3 tool/web_icons.py   (demande Pillow)
"""

from PIL import Image, ImageDraw

ICON = Image.open("ios/Runner/Assets.xcassets/AppIcon.appiconset/"
                  "Icon-App-1024x1024@1x.png").convert("RGB")
GLYPH = Image.open("assets/icon/parkradar_splash.png").convert("RGBA")


def save(image, path):
    image.save(path, optimize=True)
    print(path, image.size)


def resized(image, side):
    return image.resize((side, side), Image.LANCZOS)


def background(side):
    """Le dégradé de l'icône, refait sans son dessin."""
    start, end = ICON.getpixel((0, 0)), ICON.getpixel((1023, 1023))
    image = Image.new("RGB", (side, side))
    steps = 2 * (side - 1)
    colors = [
        tuple(round(a + (b - a) * step / steps) for a, b in zip(start, end))
        for step in range(steps + 1)
    ]
    image.putdata([colors[x + y] for y in range(side) for x in range(side)])
    return image


# Android rogne ces icônes en rond ou en goutte : le dessin tient dans le
# cercle central, 80 % de la largeur.
box = GLYPH.getbbox()
drawing = GLYPH.crop(box)
maskable = background(1024)
height = 560
width = round(drawing.width * height / drawing.height)
drawing = drawing.resize((width, height), Image.LANCZOS)
maskable.paste(drawing, ((1024 - width) // 2, (1024 - height) // 2), drawing)

for side in (192, 512):
    save(resized(ICON, side), f"web/icons/Icon-{side}.png")
    save(resized(maskable, side), f"web/icons/Icon-maskable-{side}.png")

corners = Image.new("L", (1024, 1024), 0)
ImageDraw.Draw(corners).rounded_rectangle((0, 0, 1023, 1023), 230, fill=255)
favicon = ICON.convert("RGBA")
favicon.putalpha(corners)
save(resized(favicon, 48), "web/favicon.png")
