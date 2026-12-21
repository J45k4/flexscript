"""Still Water — original two-minute Droplet cue. Run with an optional WAV path."""
from pathlib import Path
import sys
import wave

import numpy as np

RATE = 48000
TAU = np.pi * 2
rng = np.random.default_rng(20261220)
mix = np.zeros((120 * RATE, 2), dtype=np.float32)
send = np.zeros_like(mix)


def clock(seconds):
    return np.arange(round(seconds * RATE)) / RATE


def hz(key):
    return 440 * 2 ** ((key - 69) / 12)


def ramp(x):
    x = np.clip(x, 0, 1)
    return x*x*(3 - 2*x)


def env(t, attack, release):
    return ramp(t / attack) * ramp((t[-1] - t) / release)


def play(at, x, pan=0, room=.45):
    start = round(at * RATE)
    count = min(len(x), len(mix) - start)
    for ear, gain in enumerate(np.sqrt([.5 - pan/2, .5 + pan/2])):
        y = x[:count] * gain
        mix[start:start+count, ear] += y
        send[start:start+count, ear] += room*y


def air(t, lo, hi):
    n = 1 << (len(t)-1).bit_length()
    f = np.fft.rfftfreq(n, 1/RATE)
    spectrum = rng.standard_normal(len(f)) + 1j*rng.standard_normal(len(f))
    band = (1 - np.exp(-(f/lo)**4)) * np.exp(-(f/hi)**2)
    x = np.fft.irfft(spectrum * band)[:len(t)]
    return x / x.std()


def sweep(at, length, level, lo, hi, peak=.9, direction=0):
    t = clock(length)
    u = t / length
    shape = np.where(u < peak, u/peak, (1-u)/(1-peak))
    for side in (-1, 1):
        play(at, level * air(t, lo, hi) * shape**2 *
             (1 + side*direction*(2*u-1)), side*.89, .26)


# Crossfade dark and brilliant registers of a bowed section. Each desk has
# independent bow pressure, slow tuning drift and delayed vibrato.
def table(partials):
    phase = TAU*np.arange(8192)/8192
    return np.append(sum(np.sin(i*phase)*i**(-1.16) for i in range(1, partials+1)), 0.)


dark, bright, high = map(table, (3, 26, 12))


def lookup(tab, index, fraction):
    return tab[index] + fraction*(tab[index+1]-tab[index])


def strings(at, length, key, level, attack=.45, release=.55, pan=0, edge=.5):
    t = clock(length)
    shape = env(t, attack, release)
    f = hz(key)
    for desk in (-1, 1):
        start = rng.uniform(0, TAU)
        phase = f*2**(desk*rng.uniform(3, 8)/1200)*t + start
        phase += .00015*f*np.sin(rng.uniform(2, 4)*t+start)
        phase += .00009*f*np.sin(rng.uniform(28, 35)*t+start)*ramp(t/.5)
        p = (phase % 1)*8192
        i = p.astype(np.int32)
        pressure = .82 + .18*np.sin(2.4*t+start)
        a = lookup(dark, i, p-i)
        b = lookup(high if f > 700 else bright, i, p-i)
        x = a + edge*pressure*shape*(b-a)
        play(at+rng.uniform(0, .012), x*shape*pressure*level*.72, pan+desk*.38)


def chord(at, length, keys, level, attack=1, release=1, edge=.5):
    for i, key in enumerate(keys):
        strings(at, length, key, level*(1-.09*i), attack, release,
                (-.24, .33, -.44, .17, -.08)[i], edge)


def bass(at, length, key, level, attack=.12, release=.4):
    t = clock(length)
    p = TAU*hz(key)*t
    x = np.sin(p) + .38*np.sin(2*p) + .17*np.sin(3*p+.28*np.sin(t*3))
    play(at, level*x*env(t, attack, release), 0, .06)


def horn(at, length, key, level, attack=.16):
    t = clock(length)
    e = env(t, attack, min(.6, length*.45))
    for side in (-1, 1):
        p = TAU*hz(key)*(t*(1+.0017*side) + .003*np.exp(-25*t))
        p += .04*np.sin(31*t+side)
        growl = .7 + .28*np.cos(4*t+side) + .06*air(t, 12, 42)
        x = np.tanh((1+3*e*growl)*np.sin(p) + .55*e*np.sin(2*p))
        play(at, level*.63*e*x, .27*side, .32)


def glass(at, key, level, pan=0, length=5):
    t = clock(length)
    for ratio, gain in [(1, 1), (2.002, .32), (2.71, .12), (4.013, .09), (6.28, .04)]:
        p = TAU*hz(key)*ratio*t
        tone = np.sin(p+.08*np.sin(t*6)) + .5*np.sin(p*1.0018)
        x = tone*np.exp(-t*(3+ratio)/length)*env(t, .008, length*.29)
        play(at, level*gain*x, pan*rng.uniform(.65, 1), .84)


def strike(at, level, key=26, pan=0, weight=1):
    t = clock(2.8*weight)
    u = t/weight
    p = TAU*(hz(key)*t + weight*(2.5*(1-np.exp(-u*21)) + .8*(1-np.exp(-u*130))))
    drum = np.sin(p) + .42*np.sin(1.59*p)*np.exp(-u*7) + .18*np.sin(2.82*p)*np.exp(-u*12)
    play(at, level*drum*np.exp(-u*2.7)*env(t, .002, .3), pan*.22, .1)
    for side in (-1, 1):
        shell = air(t, 86, 460)*np.exp(-u*6)*.32
        snap = air(t, 630, 6400)*np.exp(-u*32)*.19
        play(at, level*(shell+snap)*env(t, .0007, .12), pan*.62+side*.36, .44)


# The mirror. D pedal with a descending semitone and an unresolved ninth.
bass(0, 23, 26, .21, 5, 3)
chord(0, 13, [45, 50, 64], .077, 5, 4, .16)
chord(9, 13, [46, 53, 57, 65], .086, 4, 3, .24)
sweep(0, 22, .026, 120, 940, .67)
for at, key, pan in [(3.2, 81, -.4), (7.4, 77, .35), (12, 76, -.25), (17, 74, .1)]:
    glass(at, key, .069, pan, 7)
sweep(17, 5.2, .11, 350, 3800, .95)
# Violet corona and release.
glass(22, 86, .16, -.26, 6)
glass(22.09, 93, .075, .5, 5)
bass(22, 6.42, 27, .33, .45, .2)
chord(22, 6.4, [46, 51, 57, 62, 69], .136, 4.7, .28, .8)
for i in range(8):
    strike(28.3-5.7*(1-i/8)**1.62, .12+i*.026, 38, (-1)**i*.5, .47)
sweep(23, 5.44, .17, 180, 5100, .94)
strike(28.5, 1.14, 26, 0, 1.45)
horn(28.5, 5.4, 38, .32)
bass(28.5, 5.5, 26, .4)
sweep(28.6, 5.35, .29, 55, 670, .54, 1)
sweep(30, 2.8, .14, 500, 4800, .47, 1)
t = clock(5)
for side in (-1, 1):
    p = TAU*(79*t + 190*(t - np.logaddexp(0, 5*(t-2.45))/5))
    play(29, .11*np.sin(p+side*.24)*env(t, 2.25, 2.5)*(1+side*(t/2.5-1)), side*.8)

# Time dilation. Long, low impacts and pinpricks of hot metal.
chord(34, 12, [50, 57, 65, 76], .09, 3, 3, .19)
for i, at in enumerate([34, 36.85, 39.4, 41.72, 43.58, 45.18, 46.4]):
    strike(at, .69 if not i else .4, 26+i%2, np.sin(i), 1.2)
    for j in range(7):
        glass(at+rng.uniform(.04, 1.24), rng.choice([74, 77, 81, 86, 88, 93]),
              rng.uniform(.009, .032), rng.uniform(-1, 1), rng.uniform(.35, 1.9))
chord(41, 6.84, [39, 46, 57, 64], .17, 6.2, .2, .84)
sweep(42, 5.9, .18, 450, 6100, .94)
strike(48, 1.45, 26, 0, 2)
sweep(47.98, 8.5, .37, 45, 920, .014)
sweep(47.99, 5, .21, 620, 7400, .008)
horn(48, 6.5, 38, .38, .05)
chord(48, 8.85, [45, 53, 60, 64], .16, .15, 2)
glass(48.1, 93, .1, .2, 8)
sweep(53, 4, .16, 130, 2700)

# Four impacts per measure. The upper melody remembers the opening.
bars = [(26, [45, 50, 53, 64]), (22, [41, 46, 53, 62]), (29, [48, 53, 57, 60]),
        (24, [43, 48, 52, 62]), (25, [45, 49, 55, 64])]
for bar, (root, notes) in enumerate(bars):
    at = 57+4.6*bar
    bass(at, 4.59, root, .35)
    chord(at, 4.61, notes, .14, .44, .39, .75)
    horn(at, 3.9, root+12, .23)
    strings(at, 4.5, [81, 77, 76, 74, 73][bar], .149, .8, .7, -.16)
    for j in range(4):
        beat = at+j*1.15
        strike(beat, [.86, .55, .66, .52][j], 26+j%2*5, np.sin(beat))
        if j in (1, 3):
            strike(beat+.8625, .29, 38, -.46, .42)
        for k, index in enumerate([0, 2, 1, 2]):
            strings(beat+k*.2875, .32, notes[index]+12, .136 if k==0 else .094,
                    .04, .23, .36*(-1)**k, .91)

# A cut to vacuum, a single reflection, then the turn.
sweep(78, 2, .18, 150, 3600, .93)
glass(82.65, 81, .048, -.51, 5)
glass(85, 80, .036, .54, 4)
bass(84, 7.72, 26, .18, 4, .45)
chord(86, 5.82, [57, 63, 64, 69], .106, 5.3, .27, .65)
sweep(87, 4.8, .18, 160, 5100, .94, -1)

# Accelerando. Compress the same motif into successively shorter phrases.
for bar, (a, b) in enumerate(zip([92, 98, 103, 107, 110.5, 113.5], [98, 103, 107, 110.5, 113.5, 116])):
    root, notes = bars[[0, 1, 2, 3, 4, 0][bar]]
    length = b-a
    bass(a, length, root, .42, .04, .23)
    horn(a, length, root+12, .29)
    chord(a, length, notes, .18, .24, .35, .89)
    strings(a, length, [81, 77, 76, 74, 73, 74][bar], .19, .31, .35, -.27, .8)
    sweep(a, length, .093, 200, 3200, .91)
    step = length/8
    for j in range(8):
        at = a+j*step
        strike(at, [.89, .36, .45, .54, .69, .34, .57, .41][j],
               26 if j%2==0 else 38, np.sin(at*4), min(1, step*1.65))
        for k in range(2):
            key = notes[[0, 1, 2, 1, 3, 2, 1, 2][(2*j+k)%8]]
            strings(at+k*step/2, step*.68, key+12, .14, .026, step*.5, .38*(-1)**k, .9)
strike(116, 1.24, 26, 0, 1.65)
glass(116, 74, .12, .23, 4)
horn(116, 2.85, 38, .19, .045)

# Diffuse hall with different early reflections in each ear. Overlap-add
# keeps the FFT size independent of the film length.
block = 131072
t = clock(2.65)
for ear in range(2):
    ir = air(t, 190, 4500)*np.exp(-2.95*t)*env(t, .072, .16)
    ir *= .17 / np.linalg.norm(ir)
    for delay, gain in zip([.034, .057, .082, .131], [.26, -.18, .14, .1]):
        ir[round(RATE*(delay+rng.uniform(-.007, .007)))] += gain
    kernel = np.fft.rfft(ir, 2*block)
    source = send[:, ear] + .42*send[:, 1-ear]
    for offset in range(0, len(source), block):
        tail = np.fft.irfft(kernel*np.fft.rfft(source[offset:offset+block], 2*block))
        dest = mix[offset:offset+2*block, ear]
        dest += tail[:len(dest)]

mix[80*RATE:82*RATE] *= (1-ramp(clock(2)/.88))[:, None]
mix[82*RATE:83*RATE] *= ramp(clock(1)/.4)[:, None]
mix[116*RATE:] *= ramp((3.93-clock(4))/3.86)[:, None]
assert np.isfinite(mix).all()
mix = np.tanh(mix*.78)
mix *= .83 / np.max(np.abs(mix))
path = Path(sys.argv[1] if len(sys.argv)>1 else 'build/droplet/long/score.wav')
path.parent.mkdir(parents=True, exist_ok=True)
with wave.open(str(path), 'wb') as out:
    out.setparams((2, 2, RATE, 0, 'NONE', ''))
    out.writeframes(np.rint(mix*32767).astype('<i2').tobytes())
