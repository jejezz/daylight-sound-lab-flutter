#!/usr/bin/env python3
"""Daylight Sound Lab 아이콘을 그려서 모든 플랫폼 아이콘을 만든다.

    python3 tool/icon/make_soundlab_icon.py

청록 둥근 카드 + 흰 파형 + 오른쪽 아래 고양이 발자국 도장. 그림은 이 파일이 직접 그린다
(고양이 원본 이미지가 필요 없다). 그린 글리프를 assets/icon/source_glyph.png(1024px)에 저장하고,
플랫폼별 크기·모양은 generate_icons.py의 함수를 그대로 쓴다. 다른 점은 둘이다:
  - 판(plate)은 크림색 단색이다.
  - Windows·Linux 아이콘은 판 없이 모양만 쓴다.
daylight-pdf-flutter의 tool/icon/make_pdf_icon.py와 같은 방식이다(conventions/icons.md "도장 방식").
도장은 모든 앱이 같은 크기(마스터 1024px에서 지름 388px)이고, 모양의 높이는 약 91%로 맞춘다.
"""
from __future__ import annotations

import math
import sys
from pathlib import Path

from PIL import Image, ImageDraw

sys.path.insert(0, str(Path(__file__).resolve().parent))
import generate_icons as gi  # noqa: E402

ROOT = Path(__file__).resolve().parents[2]

SS = 4096            # 그리는 캔버스 (180 단위 좌표 → SS)
K = SS / 180
WHITE = (255, 255, 255, 255)
MAIN = (0x0E, 0x9A, 0xA7, 255)        # 모양 색 (도장 테두리·발자국도 같은 색)
CREAM = (0xF3, 0xEE, 0xE8)
Y0 = 26              # 모양 위쪽 (180 좌표)
H = 103              # 카드 높이. 도장이 아래로 삐져나와 전체 높이(약 91%)를 채운다
STAMP_PX = 388.5     # 도장 바깥 지름(마스터 1024px 기준). daylight-pdf 아이콘의 값이며 모든 앱이 같다


def pts(*xy: float) -> list[tuple[float, float]]:
    return [(xy[i] * K, xy[i + 1] * K) for i in range(0, len(xy), 2)]


def circle(d, cx, cy, r, fill) -> None:
    d.ellipse(((cx - r) * K, (cy - r) * K, (cx + r) * K, (cy + r) * K), fill=fill)


def rrect(d, x0, y0, x1, y1, r, fill) -> None:
    d.rounded_rectangle((x0 * K, y0 * K, x1 * K, y1 * K), r * K, fill=fill)


def ellipse(d, cx, cy, rx, ry, rot, fill) -> None:
    a = math.radians(rot)
    poly = []
    for i in range(72):
        t = 2 * math.pi * i / 72
        x, y = rx * math.cos(t), ry * math.sin(t)
        poly.append(((cx + x * math.cos(a) - y * math.sin(a)) * K,
                     (cy + x * math.sin(a) + y * math.cos(a)) * K))
    d.polygon(poly, fill=fill)


def paw(d, cx, cy, s, fill) -> None:
    ellipse(d, cx, cy + 8 * s, 12 * s, 10 * s, 0, fill)
    for dx, dy, rot in ((-15, -4, -20), (-6, -14, 0), (6, -14, 0), (15, -4, 20)):
        ellipse(d, cx + dx * s, cy + dy * s, 4.5 * s, 6 * s, rot, fill)


def stroke(d, xy, w, fill) -> None:
    d.line(pts(*xy), fill=fill, width=round(w * K), joint='curve')
    for i in range(0, len(xy), 2):
        circle(d, xy[i], xy[i + 1], w / 2, fill)


def draw_glyph() -> Image.Image:
    """도장 크기가 앱마다 같도록, 모양을 맞춰 키운 뒤의 도장 지름이 STAMP_PX가 되게 도장 배율을 조정한다."""
    sc = 1.0
    for _ in range(6):
        glyph, px = _draw(sc)
        if abs(px - STAMP_PX) < 0.5:
            break
        sc *= STAMP_PX / px
    return glyph


def _draw(sc: float) -> tuple[Image.Image, float]:
    page = Image.new('RGBA', (SS, SS), (0, 0, 0, 0))
    d = ImageDraw.Draw(page)
    rrect(d, 10, Y0, 170, Y0 + H, 22, MAIN)
    for i, h in enumerate((22, 40, 62, 48, 70, 44, 58, 34, 20)):          # 흰 파형 막대
        x, cy = 28 + i * 15, Y0 + H * 0.46
        rrect(d, x - 4.5, cy - h / 2, x + 4.5, cy + h / 2, 4.5, WHITE)
    page = page.rotate(6, resample=Image.BICUBIC, center=(90 * K, 90 * K))  # -6° (반시계)

    d = ImageDraw.Draw(page)
    circle(d, 136, 140, 32 * sc, MAIN)
    circle(d, 136, 140, 28 * sc, WHITE)
    paw(d, 136, 140 + 3 * sc, 0.8 * sc, MAIN)
    art = page.crop(page.getbbox())
    scale = gi.MASTER / max(art.size)
    return (gi.centre(Image.new('RGBA', (gi.MASTER, gi.MASTER), (0, 0, 0, 0)), gi.fit(art, gi.MASTER)),
            64 * sc * K * scale)


def cream_plate(size: int) -> Image.Image:
    return Image.new('RGB', (size, size), CREAM)


def bare(glyph: Image.Image) -> Image.Image:
    return gi.centre(Image.new('RGBA', (gi.MASTER, gi.MASTER), (0, 0, 0, 0)), gi.fit(glyph, gi.MASTER))


def main() -> None:
    glyph = draw_glyph()
    gi.ICON_DIR.mkdir(parents=True, exist_ok=True)
    glyph.save(gi.ICON_DIR / 'source_glyph.png')
    print('glyph    assets/icon/source_glyph.png')

    gi.gradient = cream_plate      # 판 색: 크림 단색
    gi.MAC_GLYPH = 730
    gi.DESKTOP_GLYPH_FRACTION = 0.80
    gi.WINDOWS_GLYPH_FRACTION = 1.0

    mac = gi.macos_icon(glyph)
    mac.save(gi.ICON_DIR / 'app_icon_1024.png')
    mac.resize((256, 256), Image.LANCZOS).save(gi.ICON_DIR / 'app_icon.png')
    print('master   assets/icon/app_icon_1024.png, app_icon.png (256)')
    gi.write_macos(mac)
    gi.write_windows(glyph)
    gi.write_linux(bare(glyph))


if __name__ == '__main__':
    main()
