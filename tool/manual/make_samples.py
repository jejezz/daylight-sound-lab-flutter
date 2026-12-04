#!/usr/bin/env python3
"""사용 설명서 그림에 쓰는 견본 소리를 만든다 (실제 녹음이 아닌 합성음이라 저작권·개인정보 걱정이 없다).

    python tool/manual/make_samples.py <폴더>

만드는 파일 (48 kHz 스테레오 16비트 WAV, 시드 고정이라 늘 같은 소리):
  interview.wav  12초  말소리 + 50 Hz 험(6배음) + 약한 잡음        — 험 제거·구간 스펙트럼·프리셋
  lecture.wav    24초  띄엄띄엄한 말소리 + 큰 팬 소음 + 30 Hz 울림,
                       앞뒤에 소음만 있는 곳                        — 노이즈 억제·AI·하이패스·무음 정리
  uneven.wav     16초  크기가 들쭉날쭉한 말소리(작은 말·클립 난 말),
                       센 치찰음, DC 치우침                         — 음량 정보·컴프레서·리미터·디에서·DC
Needs numpy.
"""
import sys
import wave
from pathlib import Path

import numpy as np

RATE = 48000
VOWELS = [
    ((730, 1090, 2440), (80, 90, 120)),
    ((270, 2290, 3010), (60, 100, 120)),
    ((570, 840, 2410), (70, 80, 110)),
    ((440, 1020, 2240), (70, 90, 120)),
    ((300, 870, 2240), (60, 90, 120)),
]


def resonators(x, freqs, bws):
    """두 극 공진기(포먼트)를 나란히 건다."""
    y = np.zeros_like(x)
    for f, bw in zip(freqs, bws):
        r = np.exp(-np.pi * bw / RATE)
        th = 2 * np.pi * f / RATE
        a1, a2 = -2 * r * np.cos(th), r * r
        g = 1 - r
        y1 = y2 = 0.0
        out = np.empty_like(x)
        for i, v in enumerate(x):
            v = g * v - a1 * y1 - a2 * y2
            out[i] = v
            y2, y1 = y1, v
        y += out
    return y


def word(rng, dur, sibilance=0.15):
    """모음 하나 + (가끔) 뒤에 붙는 치찰음."""
    m = int(dur * RATE)
    t = np.arange(m) / RATE
    f0 = rng.uniform(110, 170) * (1 + 0.15 * np.sin(2 * np.pi * rng.uniform(1, 3) * t))
    phase = 2 * np.pi * np.cumsum(f0) / RATE
    src = sum(np.sin(k * phase) / k for k in range(1, 40))
    fr, bw = VOWELS[rng.integers(len(VOWELS))]
    v = resonators(src, fr, bw) * np.sin(np.pi * np.linspace(0, 1, m)) ** 0.6
    v /= np.max(np.abs(v)) + 1e-12
    tail = np.zeros(0)
    if rng.random() < 0.5:
        c = int(rng.uniform(0.04, 0.09) * RATE)
        hiss = np.diff(rng.standard_normal(c), prepend=0)  # 고음 쪽으로 기운 잡음 = "스"
        tail = sibilance * hiss * np.hanning(c)
    return np.concatenate([v, tail])


def speech(rng, secs, start, end, pause=(0.5, 1.0), gain=lambda i: 1.0, sibilance=0.15):
    x = np.zeros(int(secs * RATE))
    pos, phrase = start, 0
    while pos < end:
        g = gain(phrase)
        for _ in range(rng.integers(3, 7)):
            w = word(rng, rng.uniform(0.18, 0.38), sibilance) * g
            a = int(pos * RATE)
            if a + len(w) >= len(x):
                break
            x[a:a + len(w)] += w
            pos += len(w) / RATE + rng.uniform(0.02, 0.08)
        pos += rng.uniform(*pause)
        phrase += 1
    return x


def colored_noise(rng, n, poles):
    """흰 잡음을 한 극 저역 통과로 몇 번 거쳐 낮은 쪽이 센 잡음(팬·공조 소리)을 만든다."""
    x = rng.standard_normal(n)
    for p in poles:
        y = np.empty_like(x)
        acc = 0.0
        for i, v in enumerate(x):
            acc = p * acc + (1 - p) * v
            y[i] = acc
        x = y
    return x / np.std(x)


def write(path, left, right=None):
    right = left * 0.97 if right is None else right
    pcm = (np.clip(np.stack([left, right], axis=1), -1, 1) * 32767).astype('<i2')
    with wave.open(str(path), 'wb') as w:
        w.setnchannels(2)
        w.setsampwidth(2)
        w.setframerate(RATE)
        w.writeframes(pcm.tobytes())
    print(f'{path.name}: {len(left) / RATE:.0f} s')


def interview(out):
    rng = np.random.default_rng(7)
    secs = 12.0
    n = int(secs * RATE)
    t = np.arange(n) / RATE
    s = speech(rng, secs, 0.6, secs - 0.8)
    s *= 0.22 / np.max(np.abs(s))
    hum = sum(0.012 / k * np.sin(2 * np.pi * 50 * k * t + k) for k in range(1, 7))
    noise = np.convolve(rng.standard_normal(n), [0.5, 0.3, 0.2], 'same') * 0.012
    x = s + hum + noise
    write(out / 'interview.wav', x, x * 0.97 + 0.002 * rng.standard_normal(n))


def lecture(out):
    rng = np.random.default_rng(11)
    secs = 24.0
    n = int(secs * RATE)
    t = np.arange(n) / RATE
    s = speech(rng, secs, 2.0, secs - 3.5, pause=(1.2, 2.6))
    s *= 0.35 / np.max(np.abs(s))
    fan = colored_noise(rng, n, [0.6]) * 0.02 + rng.standard_normal(n) * 0.006
    rumble = 0.04 * np.sin(2 * np.pi * 30 * t) * (1 + 0.3 * np.sin(2 * np.pi * 0.2 * t))
    x = s + fan + rumble
    write(out / 'lecture.wav', x, x * 0.95 + 0.004 * rng.standard_normal(n))


def uneven(out):
    rng = np.random.default_rng(23)
    secs = 16.0
    n = int(secs * RATE)
    levels = [0.25, 0.08, 0.5, 2.4, 0.12, 0.4, 2.0]  # 작은 말과 넘치는 말이 섞인다
    s = speech(rng, secs, 0.5, secs - 0.8, pause=(0.4, 0.7), gain=lambda i: levels[i % len(levels)], sibilance=0.6)
    s *= 0.55
    x = np.clip(s, -1, 1) + 0.04 + rng.standard_normal(n) * 0.002  # 클립 + DC 치우침
    write(out / 'uneven.wav', x)


def main():
    if len(sys.argv) != 2:
        print(__doc__)
        return 1
    out = Path(sys.argv[1])
    out.mkdir(parents=True, exist_ok=True)
    interview(out)
    lecture(out)
    uneven(out)
    return 0


if __name__ == '__main__':
    sys.exit(main())
