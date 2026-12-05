#!/usr/bin/env python3
"""生成 nsh 界面截图测试用的假缩略图与假图标，写成 TypeScript 模块（data: URL）。

    python3 tools/make_ui_fixture_images.py ui/tests/.generated/images.ts

只用标准库（zlib 写 PNG），不依赖 Pillow。缩略图画成「窗口」：标题栏 + 几块内容色块；
图标是带圆角的纯色方块加一道斜纹，足够在截图里分辨布局与层次；
权限引导页的符号（真机上由宿主把 SF Symbols 画成 PNG）用简单的圆形记号代替。
"""

import base64
import struct
import sys
import zlib

THUMB_W, THUMB_H = 420, 270  # 216×138pt 的约 2x，比例与真实窗口相近
ICON = 120

THUMB_THEMES = [
    ((250, 250, 248), (226, 230, 236), (204, 64, 46)),
    ((30, 32, 38), (52, 56, 66), (110, 190, 140)),
    ((246, 241, 230), (232, 222, 204), (60, 120, 200)),
    ((255, 255, 255), (238, 238, 240), (240, 160, 60)),
    ((24, 28, 36), (40, 46, 60), (200, 120, 220)),
    ((236, 244, 240), (214, 230, 222), (40, 140, 110)),
]
ICON_COLORS = [(204, 64, 46), (52, 120, 246), (40, 40, 44), (250, 196, 50)]


def png(width, height, pixel):
    rows = bytearray()
    for y in range(height):
        rows.append(0)
        for x in range(width):
            rows.extend(pixel(x, y))
    def chunk(kind, data):
        body = kind + data
        return struct.pack(">I", len(data)) + body + struct.pack(">I", zlib.crc32(body) & 0xFFFFFFFF)
    header = struct.pack(">IIBBBBB", width, height, 8, 6, 0, 0, 0)
    return b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", header) + chunk(b"IDAT", zlib.compress(bytes(rows), 9)) + chunk(b"IEND", b"")


def thumb(theme):
    page, panel, accent = theme
    def pixel(x, y):
        if y < 28:  # 标题栏 + 红绿灯
            for i, color in enumerate(((255, 95, 87), (254, 188, 46), (40, 200, 64))):
                cx, cy = 18 + i * 20, 14
                if (x - cx) ** 2 + (y - cy) ** 2 <= 36:
                    return (*color, 255)
            return (*panel, 255)
        if 40 <= y < 60 and 24 <= x < 24 + 220:
            return (*accent, 255)
        if 76 <= y < THUMB_H - 24 and 24 <= x < 150:
            return (*panel, 255)
        if 76 <= y < THUMB_H - 24 and 166 <= x < THUMB_W - 24 and (y // 18) % 2 == 0:
            return (*panel, 255)
        return (*page, 255)
    return png(THUMB_W, THUMB_H, pixel)


def icon(color):
    radius = 26
    def pixel(x, y):
        dx = max(radius - x, 0, x - (ICON - 1 - radius))
        dy = max(radius - y, 0, y - (ICON - 1 - radius))
        if dx * dx + dy * dy > radius * radius:
            return (0, 0, 0, 0)
        if abs((x - y)) < 10:
            return (255, 255, 255, 255)
        return (*color, 255)
    return png(ICON, ICON, pixel)


SYMBOL = 48
JADE = (61, 140, 115)
GRAY = (128, 128, 128)
AMBER = (189, 125, 31)


def symbol(color, kind):
    """圆形记号：filled=实心圆加白色对勾，ring=空心圆，badge=实心圆加白色对勾（略大）。"""
    c = (SYMBOL - 1) / 2
    def pixel(x, y):
        d2 = (x - c) ** 2 + (y - c) ** 2
        r = SYMBOL / 2 - 2
        if kind == "ring":
            return (*color, 255) if (r - 5) ** 2 <= d2 <= r * r else (0, 0, 0, 0)
        if d2 > r * r:
            return (0, 0, 0, 0)
        # 对勾：两段粗线
        u, v = x / SYMBOL, y / SYMBOL
        on_short = 0.25 <= u <= 0.45 and abs(v - (0.5 + (u - 0.25))) < 0.07
        on_long = 0.42 <= u <= 0.76 and abs(v - (0.7 - (u - 0.42) * 1.1)) < 0.07
        return (255, 255, 255, 255) if on_short or on_long else (*color, 255)
    return png(SYMBOL, SYMBOL, pixel)


def data_url(raw):
    return "data:image/png;base64," + base64.b64encode(raw).decode("ascii")


def main(out_path):
    thumbs = [data_url(thumb(theme)) for theme in THUMB_THEMES]
    icons = [data_url(icon(color)) for color in ICON_COLORS]
    with open(out_path, "w", encoding="utf-8") as out:
        out.write("// 由 tools/make_ui_fixture_images.py 生成，不要手改。\n")
        out.write("export const thumbs: string[] = [\n")
        out.writelines(f'  "{url}",\n' for url in thumbs)
        out.write("];\nexport const icons: string[] = [\n")
        out.writelines(f'  "{url}",\n' for url in icons)
        out.write("];\n")
        out.write("export const symbols: Record<string, string> = {\n")
        for name, raw in (
            ("accessibility", symbol(GRAY, "ring")),
            ("screenRecording", symbol(GRAY, "ring")),
            ("granted", symbol(JADE, "filled")),
            ("ready", symbol(JADE, "filled")),
            ("grantedMark", symbol(JADE, "filled")),
            ("pendingMark", symbol(AMBER, "ring")),
        ):
            out.write(f'  {name}: "{data_url(raw)}",\n')
        out.write("};\n")


if __name__ == "__main__":
    main(sys.argv[1])
