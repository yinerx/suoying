#!/usr/bin/env python3
"""生成梭影的占位 App 图标（需要 Pillow）。

图形：宣纸色圆角方底，三块错位的墨色半透明窗格（「影」），
一枚朱砂色织梭从左下斜穿到右上（「梭」），梭身中间留一个穿线孔。

用法：python3 tools/make_icon.py App/Resources/Assets.xcassets/AppIcon.appiconset
"""
import json
import math
import sys
from pathlib import Path

from PIL import Image, ImageDraw, ImageFilter

S = 1024
PAPER = (244, 239, 228, 255)
INK = (38, 38, 44)
CINNABAR = (204, 64, 46, 255)


def squircle_mask(size, inset, radius):
    mask = Image.new("L", (size, size), 0)
    ImageDraw.Draw(mask).rounded_rectangle(
        [inset, inset, size - inset, size - inset], radius=radius, fill=255
    )
    return mask


def draw_panes(base):
    layer = Image.new("RGBA", base.size, (0, 0, 0, 0))
    d = ImageDraw.Draw(layer)
    panes = [((250, 300, 690, 620), 70), ((310, 360, 750, 680), 110), ((370, 420, 810, 740), 160)]
    for box, alpha in panes:
        d.rounded_rectangle(box, radius=34, fill=INK + (alpha,), outline=INK + (200,), width=6)
        x0, y0, x1, _ = box
        d.line([(x0 + 30, y0 + 52), (x1 - 30, y0 + 52)], fill=INK + (150,), width=5)
    return Image.alpha_composite(base, layer)


def shuttle_polygon(cx, cy, length, width, angle, steps=90):
    """两段圆弧围成的梭形（透镜形），沿 angle 方向。"""
    pts = []
    half = length / 2
    for i in range(steps + 1):
        t = -half + length * i / steps
        w = width / 2 * math.sqrt(max(0.0, 1 - (t / half) ** 2)) ** 1.4
        pts.append((t, w))
    outline = pts + [(t, -w) for t, w in reversed(pts)]
    ca, sa = math.cos(angle), math.sin(angle)
    return [(cx + t * ca - w * sa, cy + t * sa + w * ca) for t, w in outline]


def draw_shuttle(base):
    angle = math.radians(-32)
    cx, cy = 520, 560
    shadow = Image.new("RGBA", base.size, (0, 0, 0, 0))
    ImageDraw.Draw(shadow).polygon(shuttle_polygon(cx + 10, cy + 18, 780, 170, angle), fill=(0, 0, 0, 90))
    base = Image.alpha_composite(base, shadow.filter(ImageFilter.GaussianBlur(18)))
    layer = Image.new("RGBA", base.size, (0, 0, 0, 0))
    d = ImageDraw.Draw(layer)
    d.polygon(shuttle_polygon(cx, cy, 780, 170, angle), fill=CINNABAR)
    d.polygon(shuttle_polygon(cx - 6, cy - 10, 600, 46, angle), fill=(236, 120, 96, 160))
    eye = shuttle_polygon(cx, cy, 150, 44, angle)
    d.polygon(eye, fill=PAPER)
    return Image.alpha_composite(base, layer)


def render():
    img = Image.new("RGBA", (S, S), (0, 0, 0, 0))
    paper = Image.new("RGBA", (S, S), PAPER)
    img.paste(paper, (0, 0), squircle_mask(S, 100, 185))
    img = draw_panes(img)
    img = draw_shuttle(img)
    clip = squircle_mask(S, 100, 185)
    out = Image.new("RGBA", (S, S), (0, 0, 0, 0))
    out.paste(img, (0, 0), clip)
    return out


def main(dest):
    dest = Path(dest)
    dest.mkdir(parents=True, exist_ok=True)
    master = render()
    images = []
    for points in (16, 32, 128, 256, 512):
        for scale in (1, 2):
            px = points * scale
            name = f"icon_{points}x{points}{'@2x' if scale == 2 else ''}.png"
            master.resize((px, px), Image.LANCZOS).save(dest / name)
            images.append({"idiom": "mac", "size": f"{points}x{points}", "scale": f"{scale}x", "filename": name})
    contents = {"images": images, "info": {"author": "xcode", "version": 1}}
    (dest / "Contents.json").write_text(json.dumps(contents, indent=2) + "\n")


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else "App/Resources/Assets.xcassets/AppIcon.appiconset")
