#!/usr/bin/env python3
"""Draws the LUME app icon (a waveform with its playhead) and writes the asset catalog."""
import json
import os
from PIL import Image, ImageDraw

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
ASSETS = os.path.join(ROOT, "LumeMusic/Resources/Assets.xcassets")
S = 2048  # drawn at 2x, then downsampled
VIOLET, CORAL, WHITE = (139, 108, 255), (255, 92, 138), (255, 255, 255)


# The mark is the scrubber itself: what has played, the playhead, what is left.
BARS = (0.34, 0.62, 1.0, 0.70, 0.86, 0.52, 0.30)
PLAYHEAD = 4
WIDTH, GAP, TALLEST = 128, 92, 1100


def bar_masks():
    """Masks for the played bars, the playhead and the rest."""
    masks = [Image.new("L", (S, S), 0) for _ in range(3)]
    left = (S - len(BARS) * WIDTH - (len(BARS) - 1) * GAP) // 2
    for i, level in enumerate(BARS):
        x, h = left + i * (WIDTH + GAP), int(TALLEST * level)
        part = 0 if i < PLAYHEAD else (1 if i == PLAYHEAD else 2)
        ImageDraw.Draw(masks[part]).rounded_rectangle((x, (S - h) // 2, x + WIDTH, (S + h) // 2), WIDTH // 2, fill=255)
    return masks


def vertical(top, bottom):
    small = Image.new("RGB", (1, 2))
    small.putdata([top, bottom])
    return small.resize((S, S), Image.BILINEAR)


def icon(background, played, head, rest, rest_alpha=255):
    img = background.convert("RGBA")
    for mask, color, alpha in zip(bar_masks(), (played, head, rest), (255, 255, rest_alpha)):
        layer = Image.new("RGBA", (S, S), color + (0,))
        layer.putalpha(mask.point(lambda v: v * alpha // 255))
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


dark = icon(vertical((139, 108, 255), (98, 70, 222)), WHITE, CORAL, WHITE, 100)
darker = icon(vertical((22, 22, 24), (0, 0, 0)), VIOLET, CORAL, VIOLET, 100)
light = icon(vertical((255, 255, 255), (240, 240, 245)), VIOLET, CORAL, VIOLET, 90)
tinted = icon(vertical((0, 0, 0), (0, 0, 0)), WHITE, WHITE, WHITE, 100)
mono = icon(vertical((44, 44, 46), (20, 20, 22)), WHITE, (174, 174, 178), WHITE, 90)

write_json(os.path.join(ASSETS, "Contents.json"), {"info": {"author": "xcode", "version": 1}})
appiconset("AppIcon", [("icon.png", dark, None), ("icon-dark.png", darker, "dark"), ("icon-tinted.png", tinted, "tinted")])
appiconset("AppIconLight", [("icon.png", light, None)])
appiconset("AppIconMono", [("icon.png", mono, None)])

write_json(os.path.join(ASSETS, "AccentColor.colorset/Contents.json"), {
    "colors": [{"idiom": "universal", "color": {"color-space": "srgb", "components": {"red": "0x8B", "green": "0x6C", "blue": "0xFF", "alpha": "1.0"}}}],
    "info": {"author": "xcode", "version": 1}})

write_json(os.path.join(ASSETS, "LaunchBackground.colorset/Contents.json"), {
    "colors": [{"idiom": "universal", "color": {"color-space": "srgb", "components": {"red": "0x00", "green": "0x00", "blue": "0x00", "alpha": "1.0"}}}],
    "info": {"author": "xcode", "version": 1}})

launch = os.path.join(ASSETS, "LaunchMark.imageset")
os.makedirs(launch, exist_ok=True)
mark = Image.new("RGBA", (S, S), (0, 0, 0, 0))
for mask, color, alpha in zip(bar_masks(), (VIOLET, CORAL, VIOLET), (255, 255, 110)):
    mark.paste(Image.new("RGBA", (S, S), color + (alpha,)), (0, 0), mask)
mark.crop((264, 264, 1784, 1784)).resize((360, 360), Image.LANCZOS).save(os.path.join(launch, "mark.png"))
write_json(os.path.join(launch, "Contents.json"), {"images": [{"filename": "mark.png", "idiom": "universal", "scale": "3x"}], "info": {"author": "xcode", "version": 1}})

os.makedirs(os.path.join(ROOT, "Documentation/branding"), exist_ok=True)
sheet = Image.new("RGB", (2128, 560), (40, 40, 46))
for i, im in enumerate((dark, light, tinted, mono)):
    tile = im.resize((500, 500), Image.LANCZOS)
    round_mask = Image.new("L", (500, 500), 0)
    ImageDraw.Draw(round_mask).rounded_rectangle((0, 0, 499, 499), 112, fill=255)
    sheet.paste(tile, (26 + i * 525, 30), round_mask)
sheet.resize((1064, 280), Image.LANCZOS).save(os.path.join(ROOT, "Documentation/branding/icons.png"))
