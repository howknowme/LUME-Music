#!/usr/bin/env python3
"""Draws the LUME app icon (a glass note) and writes the asset catalog."""
import json
import os
from PIL import Image, ImageChops, ImageDraw, ImageFilter

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
ASSETS = os.path.join(ROOT, "LumeMusic/Resources/Assets.xcassets")
S = 2048  # drawn at 2x, then downsampled
VIOLET, PINK = (167, 139, 250), (244, 114, 182)


def gradient(a, b, diagonal=True):
    small = Image.new("RGB", (2, 2))
    mid = tuple((x + y) // 2 for x, y in zip(a, b))
    small.putdata([a, mid if diagonal else a, mid if diagonal else b, b])
    return small.resize((S, S), Image.BILINEAR)


def note_mask():
    """Two note heads joined by a slanted beam."""
    m = Image.new("L", (S, S), 0)
    d = ImageDraw.Draw(m)
    for cx, cy in ((690, 1430), (1350, 1290)):
        head = Image.new("L", (460, 460), 0)
        ImageDraw.Draw(head).ellipse((30, 90, 430, 390), fill=255)
        head = head.rotate(20, resample=Image.BICUBIC)
        m.paste(255, (cx - 230, cy - 230), head)
    d.rounded_rectangle((780, 620, 892, 1430), 56, fill=255)
    d.rounded_rectangle((1440, 480, 1552, 1290), 56, fill=255)
    d.polygon([(780, 650), (1552, 470), (1552, 700), (780, 880)], fill=255)
    # Round the joints.
    return m.filter(ImageFilter.GaussianBlur(10)).point(lambda v: 255 if v > 127 else 0).filter(ImageFilter.GaussianBlur(1.5))


def glow(color, center, radius, strength):
    a = Image.new("L", (S, S), 0)
    x, y = center
    ImageDraw.Draw(a).ellipse((x - radius, y - radius, x + radius, y + radius), fill=strength)
    a = a.filter(ImageFilter.GaussianBlur(radius * 0.55))
    layer = Image.new("RGBA", (S, S), color + (0,))
    layer.putalpha(a)
    return layer


def icon(background, tint_a, tint_b, lights=True, fill_alpha=165):
    img = background.convert("RGBA")
    if lights:
        img.alpha_composite(glow(tint_a, (560, 620), 520, 150))
        img.alpha_composite(glow(tint_b, (1540, 1460), 470, 120))
        # A thin halo ring gives depth behind the glass.
        ring = Image.new("L", (S, S), 0)
        ImageDraw.Draw(ring).ellipse((250, 250, S - 250, S - 250), outline=60, width=10)
        layer = Image.new("RGBA", (S, S), (255, 255, 255, 0))
        layer.putalpha(ring.filter(ImageFilter.GaussianBlur(4)))
        img.alpha_composite(layer)
    mask = note_mask()
    shadow = Image.new("RGBA", (S, S), (0, 0, 0, 0))
    shadow.putalpha(ImageChops.offset(mask, 0, 46).filter(ImageFilter.GaussianBlur(52)).point(lambda v: v * 55 // 100))
    img.alpha_composite(shadow)
    # Frosted body: blurred backdrop seen through a tinted fill.
    frosted = img.filter(ImageFilter.GaussianBlur(40))
    frosted.alpha_composite(Image.merge("RGBA", (*gradient(tint_a, tint_b).split(), Image.new("L", (S, S), fill_alpha))))
    img.paste(frosted, (0, 0), mask)
    # Top sheen.
    sheen = Image.new("L", (S, S), 0)
    ImageDraw.Draw(sheen).ellipse((200, -200, 1850, 950), fill=105)
    white = Image.new("RGBA", (S, S), (255, 255, 255, 0))
    white.putalpha(ImageChops.multiply(sheen.filter(ImageFilter.GaussianBlur(70)), mask))
    img.alpha_composite(white)
    # Bright rim on the upper-left edge, faint on the lower-right.
    for dx, dy, strength in ((10, 12, 235), (-7, -8, 110)):
        rim = ImageChops.subtract(mask, ImageChops.offset(mask, dx, dy)).filter(ImageFilter.GaussianBlur(2))
        layer = Image.new("RGBA", (S, S), (255, 255, 255, 0))
        layer.putalpha(rim.point(lambda v: v * strength // 255))
        img.alpha_composite(layer)
    return img.convert("RGB").resize((1024, 1024), Image.LANCZOS)


def write_json(path, data):
    os.makedirs(os.path.dirname(path), exist_ok=True)
    with open(path, "w") as f:
        json.dump(data, f, indent=2)


def appiconset(name, images):
    folder = os.path.join(ASSETS, name + ".appiconset")
    os.makedirs(folder, exist_ok=True)
    entries = []
    for filename, image, appearance in images:
        image.save(os.path.join(folder, filename))
        entry = {"filename": filename, "idiom": "universal", "platform": "ios", "size": "1024x1024"}
        if appearance:
            entry["appearances"] = [{"appearance": "luminosity", "value": appearance}]
        entries.append(entry)
    write_json(os.path.join(folder, "Contents.json"), {"images": entries, "info": {"author": "xcode", "version": 1}})


dark = icon(gradient((46, 16, 101), (15, 6, 26)), VIOLET, PINK)
darker = icon(gradient((24, 9, 52), (4, 1, 8)), VIOLET, PINK)
light = icon(gradient((250, 247, 255), (252, 228, 243)), (124, 58, 237), (219, 39, 119), fill_alpha=215)
tinted = icon(gradient((0, 0, 0), (0, 0, 0)), (255, 255, 255), (170, 170, 170), lights=False, fill_alpha=225).convert("L").convert("RGB")
mono = icon(gradient((28, 28, 32), (6, 6, 7)), (250, 250, 252), (130, 130, 140), fill_alpha=205)

write_json(os.path.join(ASSETS, "Contents.json"), {"info": {"author": "xcode", "version": 1}})
appiconset("AppIcon", [("icon.png", dark, None), ("icon-dark.png", darker, "dark"), ("icon-tinted.png", tinted, "tinted")])
appiconset("AppIconLight", [("icon.png", light, None)])
appiconset("AppIconMono", [("icon.png", mono, None)])

logo = os.path.join(ASSETS, "Logo.imageset")
os.makedirs(logo, exist_ok=True)
dark.resize((512, 512), Image.LANCZOS).save(os.path.join(logo, "logo.png"))
write_json(os.path.join(logo, "Contents.json"), {"images": [{"filename": "logo.png", "idiom": "universal"}], "info": {"author": "xcode", "version": 1}})

write_json(os.path.join(ASSETS, "AccentColor.colorset/Contents.json"), {
    "colors": [{"idiom": "universal", "color": {"color-space": "srgb", "components": {"red": "0x8B", "green": "0x5C", "blue": "0xF6", "alpha": "1.0"}}}],
    "info": {"author": "xcode", "version": 1}})

write_json(os.path.join(ASSETS, "LaunchBackground.colorset/Contents.json"), {
    "colors": [{"idiom": "universal", "color": {"color-space": "srgb", "components": {"red": "0x0C", "green": "0x07", "blue": "0x16", "alpha": "1.0"}}}],
    "info": {"author": "xcode", "version": 1}})

launch = os.path.join(ASSETS, "LaunchMark.imageset")
os.makedirs(launch, exist_ok=True)
mask = note_mask().crop((380, 380, 1700, 1700)).resize((360, 360), Image.LANCZOS)
mark = gradient(VIOLET, PINK).resize((360, 360))
mark.putalpha(mask)
mark.save(os.path.join(launch, "mark.png"))
write_json(os.path.join(launch, "Contents.json"), {"images": [{"filename": "mark.png", "idiom": "universal", "scale": "3x"}], "info": {"author": "xcode", "version": 1}})

os.makedirs(os.path.join(ROOT, "Documentation/branding"), exist_ok=True)
sheet = Image.new("RGB", (2128, 560), (40, 40, 46))
for i, im in enumerate((dark, light, tinted, mono)):
    tile = im.resize((500, 500), Image.LANCZOS)
    round_mask = Image.new("L", (500, 500), 0)
    ImageDraw.Draw(round_mask).rounded_rectangle((0, 0, 499, 499), 112, fill=255)
    sheet.paste(tile, (26 + i * 525, 30), round_mask)
sheet.resize((1064, 280), Image.LANCZOS).save(os.path.join(ROOT, "Documentation/branding/icons.png"))
