#!/usr/bin/env python3
"""사용 설명서 필터 카드의 그래프(주파수 응답·전달 곡선)를 SVG로 그린다.

    python tool/manual/make_curves.py

docs/manual/images/curve-*.svg 를 만든다. 계수는 엔진(rust/src/engine/filters.rs)과 같은 RBJ cookbook·버터워스 식이고,
값은 독에서 처음 켰을 때의 값(lib/player/filter_model.dart 의 filterParams)이다. Needs numpy.
"""
from pathlib import Path

import numpy as np

RATE = 48000.0
OUT = Path(__file__).resolve().parents[2] / 'docs' / 'manual' / 'images'
W, H = 640, 300
L, R, T, B = 46, 14, 14, 34  # 그림 칸 여백
VIOLET, GREY, GRID, INK = '#7c5cff', '#a0a5b8', '#e3e6f0', '#5b6178'


def rbj(kind, f0, q, gain_db=0.0):
    a = 10 ** (gain_db / 40)
    w0 = 2 * np.pi * f0 / RATE
    cw, sw = np.cos(w0), np.sin(w0)
    al = sw / (2 * q)
    if kind == 'lp':
        b = [(1 - cw) / 2, 1 - cw, (1 - cw) / 2]; c = [1 + al, -2 * cw, 1 - al]
    elif kind == 'hp':
        b = [(1 + cw) / 2, -(1 + cw), (1 + cw) / 2]; c = [1 + al, -2 * cw, 1 - al]
    elif kind == 'bp':
        b = [al, 0, -al]; c = [1 + al, -2 * cw, 1 - al]
    elif kind == 'notch':
        b = [1, -2 * cw, 1]; c = [1 + al, -2 * cw, 1 - al]
    elif kind == 'peak':
        b = [1 + al * a, -2 * cw, 1 - al * a]; c = [1 + al / a, -2 * cw, 1 - al / a]
    elif kind in ('ls', 'hs'):
        s = 2 * np.sqrt(a) * al
        if kind == 'ls':
            b = [a * ((a + 1) - (a - 1) * cw + s), 2 * a * ((a - 1) - (a + 1) * cw), a * ((a + 1) - (a - 1) * cw - s)]
            c = [(a + 1) + (a - 1) * cw + s, -2 * ((a - 1) + (a + 1) * cw), (a + 1) + (a - 1) * cw - s]
        else:
            b = [a * ((a + 1) + (a - 1) * cw + s), -2 * a * ((a - 1) + (a + 1) * cw), a * ((a + 1) + (a - 1) * cw - s)]
            c = [(a + 1) - (a - 1) * cw + s, 2 * ((a - 1) - (a + 1) * cw), (a + 1) - (a - 1) * cw - s]
    return np.array(b) / c[0], np.array(c) / c[0]


def response(sections, freqs):
    z = np.exp(-1j * 2 * np.pi * freqs / RATE)
    h = np.ones_like(z)
    for b, a in sections:
        h *= (b[0] + b[1] * z + b[2] * z * z) / (a[0] + a[1] * z + a[2] * z * z)
    return 20 * np.log10(np.abs(h) + 1e-12)


def butter(kind, f0, order):
    n = order
    return [rbj(kind, f0, 1 / (2 * np.cos(np.pi * (2 * k + 1) / (2 * n)))) for k in range(n // 2)]


SQ = 1 / np.sqrt(2)


class Plot:
    def __init__(self, xlo, xhi, ylo, yhi, log=True):
        self.xlo, self.xhi, self.ylo, self.yhi, self.log = xlo, xhi, ylo, yhi, log
        self.parts = []

    def x(self, v):
        if self.log:
            u = (np.log10(v) - np.log10(self.xlo)) / (np.log10(self.xhi) - np.log10(self.xlo))
        else:
            u = (v - self.xlo) / (self.xhi - self.xlo)
        return L + u * (W - L - R)

    def y(self, v):
        v = np.clip(v, self.ylo, self.yhi)
        return T + (self.yhi - v) / (self.yhi - self.ylo) * (H - T - B)

    def grid(self, xticks, yticks, xlabel, ylabel_fmt):
        p = self.parts
        for v, lab in xticks:
            p.append(f'<line x1="{self.x(v):.1f}" y1="{T}" x2="{self.x(v):.1f}" y2="{H - B}" stroke="{GRID}"/>')
            p.append(f'<text x="{self.x(v):.1f}" y="{H - B + 15}" text-anchor="middle">{lab}</text>')
        for v in yticks:
            stroke = '#c9cde0' if v == 0 else GRID
            p.append(f'<line x1="{L}" y1="{self.y(v):.1f}" x2="{W - R}" y2="{self.y(v):.1f}" stroke="{stroke}"/>')
            p.append(f'<text x="{L - 6}" y="{self.y(v) + 4:.1f}" text-anchor="end">{ylabel_fmt(v)}</text>')
        p.append(f'<text x="{W - R}" y="{H - 4}" text-anchor="end" fill="{GREY}">{xlabel}</text>')

    def line(self, xs, ys, color=VIOLET, width=2.6, dash=None):
        # 촘촘히 잰 점에서 눈에 보이는 꺾임만 남긴다 (좁은 노치가 빠지지 않게 촘촘히 재고, 파일은 작게).
        kept, last = [], None
        pairs = [(self.x(a), self.y(b)) for a, b in zip(xs, ys)]
        for i, (px, py) in enumerate(pairs):
            nxt = pairs[i + 1][1] if i + 1 < len(pairs) else py
            if last is None or i == len(pairs) - 1 or px - last[0] > 4 or abs(py - last[1]) > 0.6 or abs(nxt - py) > 0.6:
                kept.append((px, py))
                last = (px, py)
        pts = ' '.join(f'{a:.1f},{b:.1f}' for a, b in kept)
        d = f' stroke-dasharray="{dash}"' if dash else ''
        self.parts.append(f'<polyline points="{pts}" fill="none" stroke="{color}" stroke-width="{width}" stroke-linejoin="round"{d}/>')

    def label(self, xv, yv, text, color=VIOLET, anchor='start'):
        self.parts.append(f'<text x="{self.x(xv):.1f}" y="{self.y(yv):.1f}" fill="{color}" text-anchor="{anchor}" font-weight="700">{text}</text>')

    def save(self, name):
        body = '\n'.join(self.parts)
        svg = (f'<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 {W} {H}" width="{W}" height="{H}" '
               f'font-family="sans-serif" font-size="13" fill="{INK}">\n'
               f'<rect width="{W}" height="{H}" fill="#fff"/>\n{body}\n</svg>\n')
        (OUT / name).write_text(svg, encoding='utf-8')
        print(name)


FREQS = np.logspace(np.log10(20), np.log10(20000), 8000)
FTICKS = [(50, '50'), (100, '100'), (200, '200'), (500, '500'), (1000, '1k'), (2000, '2k'), (5000, '5k'), (10000, '10k')]


def eq_plot(name, curves, ylo=-24, yhi=12, step=6):
    p = Plot(20, 20000, ylo, yhi)
    p.grid(FTICKS, range(ylo, yhi + 1, step), 'Hz', lambda v: f'{v:+d}' if v else '0 dB')
    for c in curves:
        p.line(FREQS, response(c['sections'], FREQS), c.get('color', VIOLET), dash=c.get('dash'))
        if 'label' in c:
            p.label(*c['label'], c.get('color', VIOLET), c.get('anchor', 'start'))
    p.save(name)


def main():
    OUT.mkdir(parents=True, exist_ok=True)
    eq_plot('curve-lowpass.svg', [
        {'sections': butter('lp', 12000, 4), 'label': (1100, -18, '12 kHz · 24 dB/oct')},
        {'sections': butter('lp', 3400, 4), 'color': GREY, 'dash': '6 4', 'label': (150, -9, '라디오 목소리 3.4 kHz'), 'anchor': 'start'},
    ], ylo=-36, yhi=6)
    eq_plot('curve-shelves.svg', [
        {'sections': [rbj('ls', 200, SQ, -3)], 'label': (30, -6.5, '로우 셸프 200 Hz −3 dB')},
        {'sections': [rbj('hs', 8000, SQ, 3)], 'color': '#4c9dff', 'label': (17000, 5.2, '하이 셸프 8 kHz +3 dB'), 'anchor': 'end'},
    ], ylo=-9, yhi=9, step=3)
    eq_plot('curve-tilt.svg', [
        {'sections': [rbj('ls', 1000, SQ, -1.5), rbj('hs', 1000, SQ, 1.5)], 'label': (2500, 3.6, '+3 dB → 밝게')},
        {'sections': [rbj('ls', 1000, SQ, 3), rbj('hs', 1000, SQ, -3)], 'color': GREY, 'dash': '6 4', 'label': (2500, -5, '−6 dB → 어둡게'), 'anchor': 'start'},
    ], ylo=-9, yhi=9, step=3)
    eq_plot('curve-bandpass.svg', [
        {'sections': [rbj('bp', 1000, 1)], 'label': (1300, 2.5, '1 kHz · Q 1')},
        {'sections': [rbj('bp', 1000, 5)], 'color': GREY, 'dash': '6 4', 'label': (2300, -31, 'Q 5 (좁게)'), 'anchor': 'start'},
    ], ylo=-36, yhi=6)
    eq_plot('curve-notch.svg', [
        {'sections': [rbj('notch', 50, 20)], 'label': (600, -30, '노치 50 Hz · Q 20')},
        {'sections': [rbj('notch', 50, 20)] + [rbj('notch', 50 * k, 30) for k in range(2, 9)], 'color': GREY, 'dash': '6 4',
         'label': (600, -17, '험 제거 50 Hz · 8배음 · Q 30'), 'anchor': 'start'},
    ], ylo=-48, yhi=6, step=12)
    eq_plot('curve-peak.svg', [
        {'sections': [rbj('peak', 3000, 1, 3)], 'label': (3200, 4.6, '3 kHz · Q 1 · +3 dB')},
        {'sections': [rbj('peak', 400, 4, -6)], 'color': GREY, 'dash': '6 4', 'label': (470, -7.6, '400 Hz · Q 4 · −6 dB'), 'anchor': 'start'},
    ], ylo=-9, yhi=9, step=3)
    # 디에서: 쉴 때(항등)와 치찰음을 만나 최대로 누를 때(같은 주파수 하이 셸프 −6 dB).
    eq_plot('curve-deesser.svg', [
        {'sections': [rbj('hs', 6000, SQ, -6)], 'label': (15000, -8.2, '치찰음이 문턱을 넘을 때'), 'anchor': 'end'},
        {'sections': [], 'color': GREY, 'dash': '6 4', 'label': (30, 1.2, '평소 (그대로)'), 'anchor': 'start'},
    ], ylo=-9, yhi=3, step=3)

    # 게이트: 입력 레벨 → 출력 레벨 (문턱 −50, 1:4, 최대 감소 20 dB).
    p = Plot(-90, 0, -90, 0, log=False)
    ticks = [(-80, '−80'), (-60, '−60'), (-40, '−40'), (-20, '−20'), (0, '0')]
    p.grid(ticks, range(-90, 1, 15), '입력 dBFS', lambda v: f'{v}')
    xs = np.linspace(-90, 0, 300)
    gate = xs - np.minimum(20, np.maximum(0, (-50 - xs) * 3))
    p.line(xs, xs, GREY, 1.6, '6 4')
    p.line(xs, gate)
    p.parts.append(f'<line x1="{p.x(-50):.1f}" y1="{T}" x2="{p.x(-50):.1f}" y2="{H - B}" stroke="#e45fd6" stroke-dasharray="3 3"/>')
    p.label(-49, -4, '문턱 −50', '#e45fd6')
    p.label(-88, -55, '1:4로 줄다가', VIOLET)
    p.label(-88, -66, '최대 20 dB에서 멈춤', VIOLET)
    p.label(-30, -40, '그대로', GREY)
    p.save('curve-gate.svg')

    # 페이드: sin² 곡선 (0.5초 인, 1초 아웃).
    p = Plot(0, 6, 0, 1, log=False)
    p.grid([(0, '0'), (1, '1'), (2, '2'), (3, '3'), (4, '4'), (5, '5'), (6, '6')], [0, 0.5, 1], '초',
           lambda v: f'{int(v * 100)}%')
    xs = np.linspace(0, 6, 600)
    g = np.ones_like(xs)
    g = np.where(xs < 0.5, np.sin(np.pi / 2 * xs / 0.5) ** 2, g)
    g = np.where(xs > 5, np.sin(np.pi / 2 * (6 - xs) / 1.0) ** 2, g)
    p.line(xs, g)
    p.label(0.6, 0.86, '페이드 인 0.5초')
    p.label(4.95, 0.86, '페이드 아웃 1초', anchor='end')
    p.save('curve-fade.svg')


if __name__ == '__main__':
    main()
