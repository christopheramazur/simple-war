"""Measures recordings of the game (sound_tour.gd): how loud they are over
time, how loud the loudest moment is, and whether anything clips.

    uv run --no-project --with numpy --with pillow python .hx/tools/sound/measure.py DIR|FILE... [--sheet out.png]

Loudness is ITU-R BS.1770 (LUFS). For a game heard next to other programs,
about -23 to -18 over a busy stretch, with peaks under -1 dBFS, is usual.
The sheet has one strip per recording: its spectrogram, and over it the
loudness of every 0.4 s (white line; the left edge's ticks are 10 dB apart).
"""
import argparse
import pathlib
import wave

import numpy as np

import synth


def read(path):
    with wave.open(str(path)) as w:
        n, ch, width, rate = w.getnframes(), w.getnchannels(), w.getsampwidth(), w.getframerate()
        raw = w.readframes(n)
    if width != 2:
        raise SystemExit(f'{path}: {width * 8} bit; expected 16')
    x = np.frombuffer(raw, dtype='<i2').astype(np.float64) / 32768.0
    return x.reshape(-1, ch), rate


def moments(x, rate, size=0.4, step=0.1):
    """Loudness of each `size` seconds, one value every `step`."""
    y = np.stack([synth.weighted(x[:, c]) for c in range(x.shape[1])], axis=1)
    p = np.cumsum(np.concatenate([[0.0], (y ** 2).sum(axis=1)]))
    n, hop = int(size * rate), int(step * rate)
    at = np.arange(0, max(len(y) - n, 1), hop)
    e = (p[np.minimum(at + n, len(y))] - p[at]) / n
    return -0.691 + 10 * np.log10(np.maximum(e, 1e-10))


def gated(m):
    """The loudness of the whole: quiet stretches don't count (BS.1770)."""
    m = m[m > -70]
    if not len(m):
        return -70.0
    mean = lambda v: 10 * np.log10(np.mean(10 ** (v / 10)))
    return float(mean(m[m > mean(m) - 10]))


def strip(x, rate, m, width=1200, height=150):
    from PIL import Image, ImageDraw
    mono = x.mean(axis=1)
    n = 2048
    hop = max(len(mono) // width, 1)
    win = np.hanning(n)
    pad = np.concatenate([mono, np.zeros(n)])
    cols = [np.abs(np.fft.rfft(pad[i:i + n] * win)) for i in range(0, len(mono), hop)][:width]
    s = 20 * np.log10(np.maximum(np.array(cols).T, 1e-6))
    f = np.geomspace(40, rate / 2 * 0.98, height)[::-1]
    s = s[np.minimum((f * n / rate).astype(int), n // 2)]
    v = np.clip((s + 50) / 90, 0, 1)
    img = Image.fromarray(np.uint8(np.stack([v * 230, v ** 2 * 170, 60 + v * 60], axis=2)))
    d = ImageDraw.Draw(img)
    y = lambda lufs: height - (np.clip(lufs, -60, 0) + 60) / 60 * height
    d.line([(i / max(len(m), 1) * img.width, y(q)) for i, q in enumerate(m)], fill='white', width=2)
    for k in range(-60, 1, 10):
        d.line([(0, y(k)), (8, y(k))], fill='yellow')
    return img


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument('what', nargs='+')
    ap.add_argument('--sheet')
    a = ap.parse_args()
    files = []
    for w in map(pathlib.Path, a.what):
        files += sorted(w.glob('*.wav')) if w.is_dir() else [w]
    strips = []
    print(f'{"recording":<12} {"s":>6} {"whole":>7} {"loudest":>8} {"quiet":>7} {"peak":>6}  clipped')
    for f in files:
        x, rate = read(f)
        assert rate == synth.SR, f"{f}: {rate} Hz"
        m = moments(x, rate)
        peak = 20 * np.log10(max(np.abs(x).max(), 1e-9))
        print(f'{f.stem:<12} {len(x) / rate:6.1f} {gated(m):7.1f} {m.max():8.1f} {np.percentile(m, 10):7.1f} {peak:6.1f}  {int((np.abs(x) > 0.999).sum())}')
        if a.sheet:
            strips.append((f.stem, strip(x, rate, m)))
    if a.sheet:
        from PIL import Image, ImageDraw
        w = max(s.width for _, s in strips)
        img = Image.new('RGB', (w, sum(s.height + 18 for _, s in strips)), 'black')
        y = 0
        for name, s in strips:
            ImageDraw.Draw(img).text((4, y + 3), name, fill='white')
            img.paste(s, (0, y + 18))
            y += s.height + 18
        img.save(a.sheet)


if __name__ == '__main__':
    main()
