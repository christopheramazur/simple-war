"""The parts make_sounds.py builds its sounds from: noise, tones, struck
bodies, filters, rooms, and the loudness every file is brought to. Mono
float arrays at SR samples a second; only numpy. Each takes the random
generator it uses, so a sound comes out the same every time.
"""
import numpy as np

SR = 44100
## Every file is equally loud (see `level`): the mix is in data/ui/sound.json.
LOUD = -20.0
CEILING = -1.0


def n_of(seconds):
    return int(round(seconds * SR))


def time(seconds):
    return np.arange(n_of(seconds)) / SR


def silence(seconds):
    return np.zeros(n_of(seconds))


def put(into, x, at=0.0, gain=1.0):
    """Adds `x` to `into`, `at` seconds in (what runs past its end is lost)."""
    i = n_of(at)
    if i >= len(into):
        return into
    k = min(len(x), len(into) - i)
    into[i:i + k] += gain * x[:k]
    return into


# --- envelopes ------------------------------------------------------------------

def gone(seconds):
    """1, but for the last fifth, where it goes to 0: whatever still rings
    then would click if it were cut off."""
    return np.clip(5.0 * (1.0 - time(seconds) / seconds), 0.0, 1.0) ** 1.5


def decay(seconds, tau, attack=0.001):
    """Struck: up in `attack`, then falling to 1/e every `tau` seconds."""
    t = time(seconds)
    e = np.exp(-np.maximum(t - attack, 0.0) / tau) * gone(seconds)
    if attack > 0:
        e *= np.minimum(t / attack, 1.0)
    return e


def swell(seconds, *points):
    """Through (share of the length, height) points, smoothly."""
    xs = [p[0] * seconds for p in points]
    e = np.interp(time(seconds), xs, [p[1] for p in points])
    k = max(n_of(0.004), 1)
    return np.convolve(e, np.ones(k) / k, mode="same")


# --- sources --------------------------------------------------------------------

def noise(seconds, rng, tilt=0.0):
    """White noise, or falling by `tilt` dB an octave (3 pink, 6 brown)."""
    n = n_of(seconds)
    x = rng.standard_normal(n)
    if tilt:
        f = np.fft.rfftfreq(n, 1 / SR)
        shape = np.maximum(f, 20.0) ** (-tilt / 6.02)
        x = np.fft.irfft(np.fft.rfft(x) * shape, n)
    return x / (np.std(x) + 1e-12)


def tone(seconds, freq, phase=0.0):
    """A sine whose pitch may be an array (one value a sample)."""
    n = n_of(seconds)
    f = np.broadcast_to(np.asarray(freq, dtype=float), (n,))
    return np.sin(2 * np.pi * np.cumsum(f) / SR + phase)


def slide(seconds, start, end, tau):
    """A pitch falling (or rising) from start to end."""
    return end + (start - end) * np.exp(-time(seconds) / tau)


def struck(seconds, modes, rng=None, spread=0.0):
    """A struck body: [(hertz, tau, gain)], each ringing out by itself."""
    t = time(seconds)
    out = np.zeros_like(t)
    for f, tau, g in modes:
        if rng is not None and spread:
            f *= 1 + spread * rng.uniform(-1, 1)
            g *= 1 + 2 * spread * rng.uniform(-1, 1)
        if f < SR * 0.45:
            out += g * np.sin(2 * np.pi * f * t) * np.exp(-t / tau)
    return out * np.minimum(t / 0.0004, 1.0) * gone(seconds)


def grains(seconds, rng, count, make, first=0.0, last=1.0, crowd=1.0):
    """`count` small sounds from make(rng), strewn from `first` to `last`
    (shares of the length); crowd > 1 packs them towards the start."""
    out = silence(seconds)
    for _ in range(count):
        at = first + (last - first) * rng.uniform() ** crowd
        put(out, make(rng), at * seconds, rng.uniform(0.35, 1.0))
    return out


# --- filters --------------------------------------------------------------------

def svf(x, freq, q=0.707, kind="low"):
    """A state variable filter whose frequency may move (an array)."""
    n = len(x)
    f = np.clip(np.broadcast_to(np.asarray(freq, dtype=float), (n,)), 10.0, SR * 0.45)
    g = np.tan(np.pi * f / SR)
    k = 1.0 / q
    a1 = 1.0 / (1.0 + g * (g + k))
    a2 = g * a1
    a3 = g * a2
    xs, a1, a2, a3 = x.tolist(), a1.tolist(), a2.tolist(), a3.tolist()
    s1 = s2 = 0.0
    out = [0.0] * n
    pick = {"low": 0, "band": 1, "high": 2}[kind]
    for i in range(n):
        v3 = xs[i] - s2
        v1 = a1[i] * s1 + a2[i] * v3
        v2 = s2 + a2[i] * s1 + a3[i] * v3
        s1 = 2 * v1 - s1
        s2 = 2 * v2 - s2
        out[i] = v2 if pick == 0 else (v1 * k if pick == 1 else xs[i] - k * v1 - v2)
    return np.array(out)


def low(x, freq, q=0.707):
    return svf(x, freq, q, "low")


def high(x, freq, q=0.707):
    return svf(x, freq, q, "high")


def band(x, freq, q=1.0):
    return svf(x, freq, q, "band")


def warm(x, drive=1.5):
    """Soft clipping: denser and louder without spikes."""
    return np.tanh(drive * x / (np.max(np.abs(x)) + 1e-12)) / np.tanh(drive)


def carry(x, much=0.5):
    """Adds overtones of its depths, so that a speaker too small for the
    depths still gives the blow (the ear fills in the missing ground note)."""
    top = np.max(np.abs(x)) + 1e-12
    return x + much * top * band(np.tanh(6.0 * low(x, 380) / top), 560, 0.55)


# --- room -----------------------------------------------------------------------

def room(x, rng, seconds, wet=0.25, dark=2500.0, pre=0.012, slaps=(), tail=None):
    """The same sound in a place: `seconds` to die away, `dark` where its
    echo loses the highs, `slaps` [(delay, gain)] walls that throw it back."""
    n_ir = n_of(seconds)
    t = np.arange(n_ir) / SR
    ir = rng.standard_normal(n_ir) * np.exp(-6.9 * t / seconds)
    ir = low(ir, np.maximum(dark * np.exp(-1.6 * t / seconds), 300.0))
    ir[: n_of(0.002)] *= np.linspace(0, 1, n_of(0.002))
    ir /= np.sqrt(np.sum(ir ** 2)) + 1e-12
    length = len(x) + n_of(pre) + n_ir if tail is None else len(x) + n_of(tail)
    size = 1 << int(np.ceil(np.log2(len(x) + n_ir)))
    echo = np.fft.irfft(np.fft.rfft(x, size) * np.fft.rfft(ir, size), size)
    out = np.zeros(length)
    out[: len(x)] += x
    put(out, echo[: len(x) + n_ir], pre, wet)
    for delay, gain in slaps:
        put(out, low(x, dark), delay, gain)
    return out


# --- finishing ------------------------------------------------------------------

def ends(x, fade_in=0.0005, fade_out=0.02):
    """No click at either end, and no standing offset."""
    x = x - np.mean(x)
    a, b = max(n_of(fade_in), 1), max(n_of(fade_out), 1)
    x[:a] *= np.linspace(0, 1, a)
    x[-b:] *= np.linspace(1, 0, b) ** 2
    return x


def trim(x, floor_db=-62.0):
    """Without the silence after it has died away."""
    loud = np.flatnonzero(np.abs(x) > np.max(np.abs(x)) * 10 ** (floor_db / 20))
    return x[: loud[-1] + n_of(0.01)] if len(loud) else x


def loop(x, seconds, overlap=1.5):
    """`seconds` of x that run into their own beginning."""
    n, k = n_of(seconds), n_of(overlap)
    fade = np.sqrt(np.linspace(0, 1, k))
    out = x[:n].copy()
    out[:k] = x[:k] * fade + x[n:n + k] * fade[::-1]
    return out


def weighted(x):
    """As the ear weighs it (the K curve of ITU-R BS.1770)."""
    f = np.fft.rfftfreq(len(x), 1 / SR)
    s = 2j * np.pi * np.maximum(f, 1e-3)
    w1, w0 = 2 * np.pi * 1500.0, 2 * np.pi * 38.0
    shelf = (1.585 * s + w1) / (s + w1)
    cut = s ** 2 / (s ** 2 + s * w0 / 0.5 + w0 ** 2)
    return np.fft.irfft(np.fft.rfft(x) * shelf * cut, len(x))


def loudness(x, window=0.2):
    """The loudest `window` seconds of it, in LUFS. The ear adds up about
    200 ms, so a short click counts as the quiet thing it is."""
    p = weighted(np.concatenate([x, np.zeros(n_of(window))])) ** 2
    k = n_of(window)
    c = np.concatenate([[0.0], np.cumsum(p)])
    return -0.691 + 10 * np.log10(np.max(c[k:] - c[:-k]) / k + 1e-12)


def small_speaker(x):
    """How much quieter it is where nothing below 300 Hz comes out (a laptop,
    a phone), in dB."""
    f = np.fft.rfftfreq(len(x), 1 / SR)
    cut = np.fft.irfft(np.fft.rfft(x) / np.sqrt(1 + (300.0 / np.maximum(f, 1e-3)) ** 6), len(x))
    return loudness(x) - loudness(cut)


def level(x, loud=LOUD):
    """Brings it to `loud`, its peaks held under the ceiling."""
    top = 10 ** (CEILING / 20)
    for _ in range(4):
        x = x * 10 ** ((loud - loudness(x)) / 20)
        if np.max(np.abs(x)) <= top:
            break
        # Rounds only what stands out, so the body stays as it was.
        knee = 0.7 * top
        over = np.abs(x) > knee
        x[over] = np.sign(x[over]) * (knee + (top - knee) * np.tanh((np.abs(x[over]) - knee) / (top - knee)))
    return x * min(1.0, top / (np.max(np.abs(x)) + 1e-12))
