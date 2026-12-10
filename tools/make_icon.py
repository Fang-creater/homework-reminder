#!/usr/bin/env python3
"""生成 App 图标（1024x1024）：靛蓝渐变 + 白色时钟，象征「按时提醒」。"""
from PIL import Image, ImageDraw
import numpy as np
import os

SIZE = 1024
OUT = os.path.join(os.path.dirname(os.path.dirname(os.path.abspath(__file__))),
                   "ios", "HomeworkReminder", "HomeworkReminder",
                   "Assets.xcassets", "AppIcon.appiconset", "AppIcon-1024.png")


def gradient(size: int) -> Image.Image:
    top = np.array([79, 91, 213], dtype=np.float64)
    bottom = np.array([124, 92, 245], dtype=np.float64)
    t = np.linspace(0.0, 1.0, size).reshape(size, 1, 1)
    # 轻微斜向：左上更亮
    x = np.linspace(0.0, 1.0, size).reshape(1, size, 1)
    mix = np.clip(t * 0.85 + x * 0.15, 0.0, 1.0)
    rgb = top * (1.0 - mix) + bottom * mix
    return Image.fromarray(rgb.astype(np.uint8), "RGB").convert("RGBA")


def rounded_line(draw: ImageDraw.ImageDraw, start, end, width: int, fill):
    draw.line([start, end], fill=fill, width=width)
    for point in (start, end):
        r = width / 2
        draw.ellipse([point[0] - r, point[1] - r, point[0] + r, point[1] + r], fill=fill)


def main() -> None:
    image = gradient(SIZE)
    draw = ImageDraw.Draw(image)

    cx = cy = SIZE / 2
    radius = 296
    stroke = 52

    # 表盘外圈
    ring = [cx - radius, cy - radius, cx + radius, cy + radius]
    draw.ellipse(ring, outline=(255, 255, 255, 235), width=stroke)

    # 刻度（12 / 3 / 6 / 9 方向的短点）
    for (dx, dy) in [(0, -1), (1, 0), (0, 1), (-1, 0)]:
        px = cx + dx * (radius - 66)
        py = cy + dy * (radius - 66)
        r = 9
        draw.ellipse([px - r, py - r, px + r, py + r], fill=(255, 255, 255, 235))

    # 指针：10 点 10 分
    import math
    def hand(angle_deg: float, length: float) -> tuple:
        rad = math.radians(angle_deg - 90)
        return (cx + math.cos(rad) * length, cy + math.sin(rad) * length)

    rounded_line(draw, (cx, cy), hand(300, radius * 0.52), 44, (255, 255, 255, 245))
    rounded_line(draw, (cx, cy), hand(60, radius * 0.68), 44, (255, 255, 255, 245))

    # 中心圆点
    r = 26
    draw.ellipse([cx - r, cy - r, cx + r, cy + r], fill=(255, 255, 255, 255))

    os.makedirs(os.path.dirname(OUT), exist_ok=True)
    image.convert("RGB").save(OUT, "PNG")
    print(f"saved {OUT} ({os.path.getsize(OUT)} bytes)")


if __name__ == "__main__":
    main()
