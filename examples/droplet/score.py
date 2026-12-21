"""Generate the original 24-second stereo cue without external samples."""
import sys
import wave
import numpy as np

rate = 48000
rng = np.random.default_rng(451)
mix = np.zeros((24 * rate, 2))
tau = np.pi * 2


def time(seconds):
    return np.arange(round(seconds * rate)) / rate


def place(at, signal, pan=0.0):
    start = round(at * rate)
    end = min(start + len(signal), len(mix))
    gains = np.sqrt([0.5 - pan / 2, 0.5 + pan / 2])
    mix[start:end] += signal[:end - start, None] * gains


def wind(t, lo, hi):
    frequencies = np.fft.rfftfreq(len(t), 1 / rate)
    spectrum = np.fft.rfft(rng.normal(size=len(t)))
    shape = np.exp(-(frequencies / hi)**2) * (1 - np.exp(-(frequencies / lo)**2))
    texture = np.fft.irfft(spectrum * shape, n=len(t))
    return texture / texture.std()


def swell(t, attack, decay):
    return (1 - np.exp(-t / attack)) * np.exp(-t / decay)


# A slowly beating open fifth. Leave space before the first strike.
t = time(24)
for side in [-1, 1]:
    tone = np.zeros_like(t)
    for i, freq in enumerate([36.71, 55, 73.42, 110, 146.84, 220, 293.66]):
        tone += np.sin(tau * (freq + side * 0.065 * (i + 1)) * t + 0.27 * np.sin(t * (i + 1))) / (i + 1)
    envelope = np.interp(t, [0, 3.3, 5.3, 5.7, 7.5, 8, 15, 21, 23.8], [0, .13, .22, .025, .01, .11, .13, .21, 0])
    place(0, (tone + wind(t, 48, 260) * .15) * envelope, side * .76)
    u = time(2.07)
    rising = np.sin(tau * (377 * u + 145 * u**2 + 23 * u**4) + side * .62)
    place(3.32, (rising * .084 + wind(u, 750, 5100) * .047) * (u / 2.07)**2, side)
    for freq in [587.33, 881.2, 1174.66, 1763.0]:
        place(3.41, np.sin(tau * (freq + side * .32) * t) * swell(t, .21, 1.12) * .038, side * .72)


def hit(at, power, pan):
    u = time(2.7)
    freq = rng.uniform(39, 51)
    sub = np.sin(tau * (freq * u + 4.3 * (1 - np.exp(-24 * u))))
    place(at, .77 * power * sub * swell(u, .004, .38), pan * .4)
    for ear in [-1, 1]:
        body = wind(u, 34, 157) * swell(u, .019, .56) * .31
        crack = wind(u, 830, 6800) * swell(u, .0007, .042) * .18
        tail = wind(u, 215, 1250) * swell(u, .009, .22) * .105
        place(at, power * (body + crack + tail), pan * .61 + ear * .36)


hit(5.37, .82, .29)
hit(7.61, 1.48, 0)
for i in range(1, 55):
    at = 10.08 + i * .235
    row, col = divmod(i, 11)
    pan = (col / 5 - 1) * (-1)**row
    hit(at, .58 if col == 0 else rng.uniform(.26, .44), pan)
    if col == 0:
        u = time(1.7)
        place(at, np.sin(tau * (291 * u + 50 * np.exp(-u * 2))) * swell(u, .02, .44) * .135, pan)
# Short, asymmetric echoes and a gentle peak limiter.
for delay, gain in [(.119, .135), (.293, .087), (.446, .052)]:
    k = round(delay * rate)
    mix[k:] += mix[:-k, ::-1] * gain
mix *= np.clip((24 - t) / 1.45, 0, 1)[:, None]
mix = np.tanh(mix * 1.18) * .86
with wave.open(sys.argv[1], 'wb') as out:
    out.setparams((2, 2, rate, 0, 'NONE', ''))
    out.writeframes((mix * 32767).astype('<i2').tobytes())
