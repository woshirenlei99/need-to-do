#!/usr/bin/env python3
"""Render the DayFlow app icon (1024×1024, no alpha). Requires Pillow."""

from __future__ import annotations

import math
from pathlib import Path

from PIL import Image, ImageChops, ImageDraw, ImageFilter


ROOT = Path(__file__).resolve().parent.parent
OUT = ROOT / "DayFlow" / "Resources" / "Assets.xcassets" / "AppIcon.appiconset" / "AppIcon.png"
SCALE = 2
W = H = 1024 * SCALE


def px(value: float) -> int:
    return int(round(value * SCALE))


def rgb(hex_value: str) -> tuple[int, int, int]:
    value = hex_value.lstrip("#")
    return tuple(int(value[i : i + 2], 16) for i in (0, 2, 4))  # type: ignore[return-value]


def rounded_mask(size: int, radius: int) -> Image.Image:
    mask = Image.new("L", (size, size), 0)
    ImageDraw.Draw(mask).rounded_rectangle((0, 0, size - 1, size - 1), radius=radius, fill=255)
    return mask


def linear_gradient(size: int, start: tuple[int, int, int], end: tuple[int, int, int]) -> Image.Image:
    image = Image.new("RGB", (size, size))
    pixels = image.load()
    for y in range(size):
        for x in range(size):
            t = (0.62 * x / size + 0.38 * y / size)
            pixels[x, y] = tuple(
                int(round(start[i] + (end[i] - start[i]) * t)) for i in range(3)
            )
    return image


def main() -> None:
    background = linear_gradient(W, rgb("F8F2E7"), rgb("E7DAC4")).convert("RGBA")

    # Soft warm glow behind the planner card.
    glow = Image.new("RGBA", (W, H), (0, 0, 0, 0))
    ImageDraw.Draw(glow).ellipse(
        (px(90), px(60), px(934), px(904)), fill=(255, 250, 235, 120)
    )
    glow = glow.filter(ImageFilter.GaussianBlur(px(80)))
    background.alpha_composite(glow)

    # Planner card shadow.
    card_left, card_top, card_right, card_bottom = 108, 108, 916, 916
    shadow = Image.new("RGBA", (W, H), (0, 0, 0, 0))
    ImageDraw.Draw(shadow).rounded_rectangle(
        (
            px(card_left),
            px(card_top + 26),
            px(card_right),
            px(card_bottom + 26),
        ),
        radius=px(202),
        fill=(54, 43, 27, 56),
    )
    shadow = shadow.filter(ImageFilter.GaussianBlur(px(48)))
    background.alpha_composite(shadow)

    draw = ImageDraw.Draw(background)
    draw.rounded_rectangle(
        (px(card_left), px(card_top), px(card_right), px(card_bottom)),
        radius=px(202),
        fill=rgb("FFFDF7") + (255,),
        outline=rgb("E4DACA") + (255,),
        width=px(2),
    )

    # Hour grid, deliberately light so the colour blocks carry the icon.
    for y in (418, 510, 602, 694, 786):
        draw.line(
            (px(154), px(y), px(870), px(y)),
            fill=rgb("DED5C6") + (255,),
            width=px(2.5),
        )
    for index in range(1, 5):
        x = 150 + (724 / 5) * index
        draw.line(
            (px(x), px(372), px(x), px(810)),
            fill=rgb("EBE4D8") + (255,),
            width=px(1.5),
        )

    colors = ["CC423D", "C97516", "17846D", "3268C4", "7350B8"]
    dark_colors = ["9F2E31", "9A5510", "10624F", "254E98", "563891"]
    heights = [462, 392, 332, 272, 212]
    bar_width = 86
    bar_gap = 53
    total_width = 5 * bar_width + 4 * bar_gap
    start_x = (1024 - total_width) / 2
    bottom = 818

    # Baseline (a quiet timeline axis).
    draw.rounded_rectangle(
        (px(140), px(bottom + 3), px(884), px(bottom + 17)),
        radius=px(7),
        fill=rgb("20251F") + (255,),
    )
    draw.ellipse(
        (px(124), px(bottom - 1), px(144), px(bottom + 19)),
        fill=rgb("20251F") + (255,),
    )
    draw.ellipse(
        (px(880), px(bottom - 1), px(900), px(bottom + 19)),
        fill=rgb("20251F") + (255,),
    )

    for index in range(5):
        x0 = start_x + index * (bar_width + bar_gap)
        top = bottom - heights[index]

        # Soft shadow in the bar's own colour.
        bar_shadow = Image.new("RGBA", (W, H), (0, 0, 0, 0))
        ImageDraw.Draw(bar_shadow).rounded_rectangle(
            (px(x0), px(top + 14), px(x0 + bar_width), px(bottom - 4)),
            radius=px(31),
            fill=rgb(dark_colors[index]) + (72,),
        )
        bar_shadow = bar_shadow.filter(ImageFilter.GaussianBlur(px(16)))
        background.alpha_composite(bar_shadow)
        draw = ImageDraw.Draw(background)

        # Main cuboid face.
        draw.rounded_rectangle(
            (px(x0), px(top), px(x0 + bar_width), px(bottom - 6)),
            radius=px(31),
            fill=rgb(colors[index]) + (255,),
        )
        # Alpha overlays must be composited as layers; drawing translucent
        # fills directly on an RGBA canvas overwrites instead of blending.
        mask = Image.new("L", (W, H), 0)
        ImageDraw.Draw(mask).rounded_rectangle(
            (px(x0), px(top), px(x0 + bar_width), px(bottom - 6)),
            radius=px(31),
            fill=255,
        )
        highlight_layer = Image.new("RGBA", (W, H), (0, 0, 0, 0))
        highlight_draw = ImageDraw.Draw(highlight_layer)
        highlight_draw.rounded_rectangle(
            (px(x0 + 10), px(top + 10), px(x0 + bar_width - 10), px(top + 38)),
            radius=px(14),
            fill=(255, 255, 255, 42),
        )
        highlight_draw.rectangle(
            (px(x0 + bar_width - 20), px(top + 22), px(x0 + bar_width - 3), px(bottom - 22)),
            fill=(0, 0, 0, 40),
        )
        highlight_layer.putalpha(
            ImageChops.multiply(highlight_layer.getchannel("A"), mask)
        )
        background.alpha_composite(highlight_layer)
        draw = ImageDraw.Draw(background)

        # Priority gem resting on the top of the bar.
        cx = x0 + bar_width / 2
        cy = top + 2
        gem_w, gem_h = 58, 68
        points = [
            (px(cx), px(cy - gem_h * 0.56)),
            (px(cx + gem_w * 0.5), px(cy - gem_h * 0.16)),
            (px(cx), px(cy + gem_h * 0.58)),
            (px(cx - gem_w * 0.5), px(cy - gem_h * 0.16)),
        ]
        draw.polygon(points, fill=rgb(dark_colors[index]) + (255,))
        gem_highlight = [
            (px(cx), px(cy - gem_h * 0.44)),
            (px(cx + gem_w * 0.20), px(cy - gem_h * 0.18)),
            (px(cx), px(cy + gem_h * 0.22)),
            (px(cx - gem_w * 0.20), px(cy - gem_h * 0.18)),
        ]
        gem_layer = Image.new("RGBA", (W, H), (0, 0, 0, 0))
        gem_draw = ImageDraw.Draw(gem_layer)
        gem_draw.polygon(gem_highlight, fill=(255, 255, 255, 62))
        # Tiny warm-white centre dot keeps the gem legible after downscaling.
        gem_draw.ellipse(
            (px(cx - 6), px(cy - 4), px(cx + 6), px(cy + 8)),
            fill=(255, 250, 241, 235),
        )
        background.alpha_composite(gem_layer)
        draw = ImageDraw.Draw(background)

    # A small sun/check stamp in the upper-right of the card.
    stamp_center = (782, 264)
    draw.ellipse(
        (px(stamp_center[0] - 50), px(stamp_center[1] - 50),
         px(stamp_center[0] + 50), px(stamp_center[1] + 50)),
        fill=rgb("20251F") + (255,),
    )
    draw.line(
        [
            (px(760), px(267)),
            (px(777), px(284)),
            (px(807), px(246)),
        ],
        fill=rgb("FFF6E7") + (255,),
        width=px(10),
        joint="curve",
    )
    # Thin sun-at-top-left ornament: a dot and two strokes.
    draw.ellipse((px(233), px(242), px(277), px(286)), fill=rgb("C8532E") + (255,))
    draw.line((px(255), px(222), px(255), px(205)), fill=rgb("C8532E") + (255,), width=px(8))
    draw.line((px(218), px(235), px(203), px(226)), fill=rgb("C8532E") + (255,), width=px(8))
    draw.line((px(292), px(230), px(303), px(218)), fill=rgb("C8532E") + (255,), width=px(8))

    # Downsample for crisp edges and save opaque 1024 icon.
    final = background.resize((1024, 1024), Image.Resampling.LANCZOS).convert("RGB")
    OUT.parent.mkdir(parents=True, exist_ok=True)
    final.save(OUT, "PNG", optimize=True)
    print(f"Wrote {OUT} ({OUT.stat().st_size} bytes)")


if __name__ == "__main__":
    main()
