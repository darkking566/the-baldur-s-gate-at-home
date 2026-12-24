"""用合成的方式產生 audio/*.wav（32kHz；音效單聲道，音樂與觀眾聲立體聲）。需要 numpy。執行：python tools/make_audio.py"""
import numpy as np, wave, os
R = 32000
rng = np.random.default_rng(7)
T = lambda s: np.arange(int(R * s)) / R
sin = lambda f, t: np.sin(2 * np.pi * f * t)
def sweep(a, b, s, k=1.0):
    t = T(s); f = a * (b / a) ** ((t / s) ** k); return np.sin(2 * np.pi * np.cumsum(f) / R)
def env(x, a=0.004, d=None, p=1.0):
    n = len(x); t = np.arange(n) / R; d = d or n / R / 4
    e = np.minimum(1, t / a) * np.exp(-(t / d) ** p); e *= np.minimum(1, (n - np.arange(n)) / (R * 0.01)); return x * e
def band(x, lo, hi):
    X = np.fft.rfft(x); f = np.fft.rfftfreq(len(x), 1 / R)
    X *= 1 / (1 + (lo / np.maximum(f, 1)) ** 4) * 1 / (1 + (f / hi) ** 4); return np.fft.irfft(X, len(x))
def nz(s, lo=20, hi=15000): return band(rng.normal(0, 1, int(R * s)), lo, hi) 
def norm(x): return x / (np.max(np.abs(x)) + 1e-9)
def mix(*a):
    n = max(int(R * o) + len(x) for x, o, g in a); y = np.zeros(n)
    for x, o, g in a: i = int(R * o); y[i:i + len(x)] += norm(x) * g
    return y
def reverb(x, s=1.2, wet=0.25):
    ir = nz(s, 200, 6000) * np.exp(-T(s) / (s / 5)); n = len(x) + len(ir)
    y = np.fft.irfft(np.fft.rfft(x, n) * np.fft.rfft(ir, n), n); z = np.zeros(n); z[:len(x)] = norm(x); return z * (1 - wet) + norm(y) * wet
def save(name, x, peak=0.85):
    x = np.tanh(norm(x) * 1.15) ; x = norm(x) * peak
    if x.ndim == 1: k = min(480, len(x)); x[-k:] *= np.linspace(1, 0, k)  # 音效收尾淡出，不留喀聲
    with wave.open(f'audio/{name}.wav', 'w') as w:
        w.setnchannels(x.ndim); w.setsampwidth(2); w.setframerate(R); w.writeframes((x * 32767).astype('<i2').tobytes())
def bell(f, s=1.0, parts=((1, 1), (2.01, .5), (2.99, .3), (4.2, .18))):
    t = T(s); return sum(g * sin(f * m, t) * np.exp(-t * (3 + m * 1.4) / s) for m, g in parts) * np.minimum(1, t / .003)
def pluck(f, s=1.4, bright=0.5):
    n = int(R * s); p = max(2, int(R / f)); buf = rng.uniform(-1, 1, p); buf = band(np.tile(buf, 3), 40, 1500 + 6000 * bright)[p:2 * p]; out = np.empty(n)
    for i in range(0, n, p):
        m = min(p, n - i); out[i:i + m] = buf[:m]; buf = 0.996 * (0.5 * buf + 0.5 * np.roll(buf, 1))
    return out * np.minimum(1, (n - np.arange(n)) / 800) * np.minimum(1, np.arange(n) / 90)
def drum(f=70, s=0.5): return mix((env(sweep(f * 2.4, f, s, 0.35), 0.002, s / 3), 0, 1), (env(nz(0.05, 200, 3000), .001, .012), 0, .3))
os.makedirs('audio', exist_ok=True)
save('click', env(mix((sweep(900, 500, .05), 0, 1), (nz(.03, 2000, 8000), 0, .4)), .001, .014), .45)
save('hover', env(sin(1250, T(.04)), .002, .01), .22)
save('deny', mix((env(sin(170, T(.12)) + .5 * sin(255, T(.12)), .003, .05), 0, 1), (env(sin(140, T(.14)), .003, .05), .09, 1)), .4)
save('turn', reverb(mix((bell(587, .6), 0, .8), (bell(880, .7), .08, .7)), .8, .3), .4)
save('dice', mix(*[(env(nz(.05, 900, 7000) + .8 * sin(f, T(.05)), .001, .009), o, g) for f, o, g in ((1900, 0, .7), (2300, .09, .8), (1700, .17, .9), (2500, .24, .7), (2050, .30, .6), (1850, .35, 1.))]), .6)
save('step', mix((env(nz(.11, 90, 900), .002, .025), 0, 1), (env(nz(.08, 1500, 5000), .004, .02), .012, .3)), .3)
save('swing', env(band(nz(.2) * np.hanning(int(R * .2)), 500, 3800), .03, .12), .5)
save('whoosh', nz(.42, 250, 2600) * np.hanning(int(R * .42)) ** 1.5, .6)
save('miss', nz(.22, 900, 6000) * np.hanning(int(R * .22)) ** 2, .35)
save('hit', mix((env(sweep(210, 60, .16), .001, .05), 0, 1), (env(nz(.12, 300, 5000), .001, .025), 0, .8), (env(sin(2100, T(.09)) + sin(3170, T(.09)), .001, .02), 0, .2)), .75)
_thud = (env(sweep(210, 60, .16), .001, .05), 0, 1)
METAL = ((1, 1), (1.51, .7), (2.32, .55), (3.17, .4), (4.43, .3), (5.9, .2))  # 不成整數倍才像鐵片
save('hit_metal', reverb(mix((_thud[0], 0, .6), (bell(820, .45, METAL), .002, .8), (env(nz(.06, 2500, 10000), .001, .012), 0, .6)), .4, .15), .7)
save('hit_bone', mix((env(sweep(330, 120, .09), .001, .02), 0, .7), *[(env(sin(f, T(.06)) + .6 * sin(f * 2.7, T(.06)), .0005, .008), o, g) for f, o, g in ((980, 0, 1), (1340, .035, .6), (760, .07, .45))], (env(nz(.05, 1500, 7000), .001, .01), 0, .5)), .7)
save('hit_wood', mix((env(sweep(240, 130, .12), .001, .035), 0, 1), (env(sin(520, T(.09)), .001, .016), 0, .7), (env(nz(.07, 500, 3500), .001, .018), 0, .7)), .75)
save('hit_ghost', reverb(mix((nz(.3, 700, 3500) * np.hanning(int(R * .3)), 0, .7), (env(sweep(620, 240, .35), .01, .1), 0, .6)), .9, .45), .5)
save('parry', reverb(mix((bell(1370, .7, METAL), 0, 1), (bell(1790, .4, METAL), .012, .5), (env(nz(.05, 3000, 12000), .001, .01), 0, .6)), .6, .2), .5)
save('crit', reverb(mix((env(sweep(260, 38, .4), .001, .12), 0, 1), (env(nz(.25, 300, 7000), .001, .05), 0, .9), (bell(1480, .6), .01, .5), (env(nz(.2, 2000, 9000), .001, .05), .05, .35)), .7, .2), .95)
save('arrow', mix((env(nz(.05, 800, 5000), .001, .012), 0, .8), (nz(.2, 1500, 7000) * np.hanning(int(R * .2)), .02, .55), (env(sin(190, T(.1)), .001, .03), 0, .6)), .5)
save('fire', mix((nz(.6, 120, 1800) * np.exp(-T(.6) * 5) * np.minimum(1, T(.6) / .04), 0, 1), (env(sweep(180, 60, .4), .01, .15), 0, .6), (nz(.5, 2500, 9000) * (rng.random(int(R * .5)) > .992) * np.exp(-T(.5) * 4), .05, .5)), .7)
save('explosion', reverb(mix((env(sweep(130, 26, 1.1, .5), .002, .35), 0, 1), (env(nz(1.1, 40, 1300), .002, .28), 0, 1), (env(nz(.2, 800, 9000), .001, .04), 0, .6)), 1.2, .25), .98)
save('ice', reverb(mix(*[(bell(f, .5, ((1, 1), (2.76, .6), (5.4, .3))), o, .6) for f, o in ((1700, 0), (2300, .04), (2900, .07), (2050, .12))], (env(nz(.25, 3500, 12000), .002, .06), 0, .5)), .6, .25), .55)
t = T(.35); save('zap', env(np.sign(sin(90, t) + rng.normal(0, .8, len(t))) * (.5 + .5 * np.sign(sin(37, t))) * .5 + sweep(3000, 300, .35) * .5, .001, .1), .5)
save('dark', reverb(mix((env(sweep(320, 70, .7) * (1 + .5 * sin(17, T(.7))), .03, .28), 0, 1), (env(sweep(330, 74, .7), .03, .28), 0, .8), (nz(.6, 100, 900) * np.hanning(int(R * .6)), 0, .5)), 1., .35), .45)
save('holy', reverb(mix(*[(bell(f, 1.1), o, .6) for f, o in ((784, 0), (988, .05), (1175, .1), (1568, .16))]), 1.2, .4), .55)
save('heal', reverb(mix(*[(bell(f, .9), o, .6) for f, o in ((523, 0), (659, .08), (784, .16), (1047, .24))]), 1., .35), .5)
save('buff', reverb(mix((env(sweep(220, 660, .4), .05, .22), 0, .7), (bell(880, .7), .14, .6), (bell(1320, .7), .2, .4)), .8, .3), .5)
save('cast', reverb(env(sweep(260, 900, .35) * .5 + sweep(390, 1350, .35) * .3 + nz(.35, 2000, 7000) * .15, .08, .25), .6, .3), .4)
save('blink', reverb(env(sweep(300, 2400, .22), .01, .1) + env(sweep(2400, 500, .22), .06, .08), .7, .35), .5)
save('gas', nz(.7, 700, 4200) * np.minimum(1, T(.7) / .05) * np.exp(-T(.7) * 4), .45)
save('glass', mix(*[(bell(f, .22, ((1, 1), (2.3, .6))), o, .6) for f, o in ((2600, 0), (3400, .015), (4100, .03), (3000, .05))], (env(nz(.15, 3000, 12000), .001, .03), 0, .9)), .55)
g = T(1.0); voice = sum(np.sin(2 * np.pi * np.cumsum((95 - 25 * g) * m * (1 + .03 * sin(23, g))) / R) / m for m in range(1, 14)); save('roar', reverb(env(band(voice + nz(1.0, 100, 1800) * .8, 70, 1500), .07, .5, 2), .8, .2), .8)
save('quake', reverb(mix((env(nz(1.1, 25, 260), .01, .4), 0, 1), (env(sweep(75, 28, .9), .004, .35), 0, 1), (env(nz(.6, 400, 2500), .01, .12), .03, .3)), .8, .15), .95)
save('meteor', mix((nz(.9, 150, 2200) * (T(.9) / .9) ** 2, 0, .8), (sweep(900, 140, .9) * (T(.9) / .9) ** 1.5, 0, .5)), .7)
save('death', reverb(mix((env(sweep(200, 50, .5), .005, .18), 0, 1), (env(nz(.5, 80, 900), .01, .14), .05, .7), (env(sweep(70, 38, .4), .002, .12), .3, .9)), .7, .2), .6)
save('coin', mix(*[(bell(f, .35, ((1, 1), (2.7, .5))), o, .6) for f, o in ((2093, 0), (2637, .06), (3136, .11))]), .4)
save('level', reverb(mix(*[(bell(f, 1.), o, .7) for f, o in ((523, 0), (659, .09), (784, .18), (1047, .28), (1319, .4))]), 1.2, .35), .6)
def horn(f, s): 
    t = T(s); x = sum(np.sin(2 * np.pi * f * m * t + .25 * sin(5, t)) / m ** 1.25 for m in range(1, 12)); return band(x, 80, 1700) * np.minimum(1, t / .06) * np.minimum(1, (s - t) / .15)
save('horn', reverb(mix((horn(146.8, .5), 0, 1), (horn(220, 1.1), .42, 1), (horn(146.8, 1.1), .42, .6)), 1.5, .35), .65)
save('victory', reverb(mix(*[(horn(f, d), o, 1) for f, o, d in ((293.7, 0, .25), (293.7, .2, .2), (440, .4, .35), (587.3, .75, 1.3), (440, .75, 1.3), (370, .75, 1.3))], (drum(60, .7), .75, 1.)), 1.6, .3), .7)
save('defeat', reverb(mix(*[(horn(f, d), o, 1) for f, o, d in ((220, 0, .6), (196, .55, .6), (174.6, 1.1, .7), (146.8, 1.7, 1.8), (110, 1.7, 1.8))], (drum(45, 1.), 1.7, 1.)), 1.8, .4), .65)
# ---- 音樂：無縫循環，尾巴疊回開頭 ----
def loop(events, length, peak):
    n = int(R * length); y = np.zeros((n, 2)); spread = np.random.default_rng(1)
    for x, o, g in events:
        p = spread.uniform(-.45, .45) * (len(x) < R * 3) * (g < .9)  # 低音與長音放中間，其餘左右散開
        x = norm(x) * g; i = int(R * o) % n; k = (i + np.arange(len(x))) % n
        for ch, w in ((0, 1 - p), (1, 1 + p)): np.add.at(y[:, ch], k, x * w)
    out = y.copy()
    for ch in (0, 1):  # 左右各自的殘響；循環摺積，接縫也連續
        ir = nz(1.6, 200, 4500) * np.exp(-T(1.6) * 3); z = np.fft.irfft(np.fft.rfft(y.mean(1)) * np.fft.rfft(ir, n), n); out[:, ch] += norm(z) * np.max(np.abs(y)) * .28
    return out
A = 110.0; note = lambda k: A * 2 ** (k / 12)
def pad(f, s):
    t = T(s); x = sum(np.sin(2 * np.pi * f * d * m * t + m) / m ** 1.6 for m in range(1, 7) for d in (.997, 1, 1.004)); return band(x, 60, 1100) * np.sin(np.pi * np.minimum(1, t / s)) ** .7
def battle(boss):
    b = 60 / (132 if boss else 112); bars = 16; ev = []; r = np.random.default_rng(3)
    chords = [(0, 3, 7), (0, 3, 7), (-4, 0, 3), (-2, 2, 5)] if not boss else [(0, 3, 6), (0, 3, 7), (1, 5, 8), (-1, 2, 6)]
    scale = [0, 2, 3, 5, 7, 8, 10, 12] if not boss else [0, 1, 3, 5, 6, 8, 11, 12]
    low, tom, hat = drum(48, .7), drum(82, .4), env(nz(.06, 5000, 12000), .001, .015)
    for m in range(bars):
        o = m * 4 * b; c = chords[m // 2 % 4]
        for k in (0, 1.5, 2, 3.5) if m % 2 else (0, 2, 2.5): ev.append((low, o + k * b, .95))
        for k in range(16 if boss or m >= 8 else 8):
            q = k * 4 / (16 if boss or m >= 8 else 8)
            if r.random() < .55: ev.append((tom, o + q * b, .22 + .25 * (k % 4 == 3)))
            ev.append((hat, o + q * b, .05 + .05 * (k % 2)))
        for k in c: ev.append((pad(note(k), 4.6 * b), o, .22))
        for k in range(8): ev.append((pluck(note(c[0] - 12 + (0 if k % 4 else 0) + (12 if k in (3, 6) else 0)), .5, .4), o + k * .5 * b, .5))
        if m >= 4:
            for k in range(8):
                if r.random() < (.75 if m >= 8 else .5): ev.append((pluck(note(12 + int(r.choice(scale))), .9, .8), o + k * .5 * b, .3))
        if m % 8 >= 6: ev.append((horn(note(c[2]), 3.6 * b), o, .3))
    return loop(ev, bars * 4 * b, 1)
# ---- 觀眾：很多人聲疊在一起，每個人是帶母音共鳴的鋸齒波，音高與音量慢慢飄 ----
def voices(s, count, hot, seed):
    r = np.random.default_rng(seed); n = int(R * s); t = np.arange(n) / R; y = np.zeros((n, 2))
    slow = lambda lo, hi, m: np.interp(t, np.linspace(0, s, m), np.append(q := r.uniform(lo, hi, m - 1), q[0]))
    for _ in range(count):
        f = r.choice([115, 130, 150, 200, 235]) * r.uniform(.9, 1.1) * (1 + hot * .5) * slow(.92, 1.1, 9); ph = 2 * np.pi * np.cumsum(f) / R
        x = 2 * ((ph / (2 * np.pi)) % 1) - 1; a, b_ = r.choice([(700, 1150), (550, 900), (430, 1900), (620, 1350)])
        x = band(x, a * .75, a * 1.3) + .5 * band(x, b_ * .85, b_ * 1.2) + .1 * nz(s, 1200, 4000)[:n]; g = slow(0, 1, int(s * 2.2)) ** 2 + hot * .5; p = r.uniform(.15, .85); y[:, 0] += x * g * p; y[:, 1] += x * g * (1 - p)
    return y
c = voices(12, 34, 0, 21); k = R * 2; w = np.linspace(0, 1, k)[:, None]; c[:k] = c[:k] * w ** .5 + c[-k:] * (1 - w) ** .5; save('crowd', c[:-k], .5)
c = voices(2.6, 40, 1, 22); t = T(2.6); save('cheer', c * (np.minimum(1, t / .25) * np.exp(-np.maximum(0, t - .7) * 1.7) * np.minimum(1, (2.6 - t) / .3))[:, None], .6)
save('music_battle', battle(False), .62); save('music_boss', battle(True), .66)
def calm(seed, bpm, bars, prog, lead):
    b = 60 / bpm; ev = []; r = np.random.default_rng(seed); sc = [0, 3, 5, 7, 10, 12, 15, 17]
    i = 3
    for m in range(bars):
        o = m * 4 * b; c = prog[m // 2 % len(prog)]
        for k in c: ev.append((pad(note(k), 5 * b), o, .2))
        for j, k in enumerate((0, 1, 2, 1, 2, 1)): ev.append((pluck(note(c[k] + 12), 2., .25), o + j * .667 * b, .38))
        ev.append((pluck(note(c[0] - 12), 2.4, .15), o, .5))
        if m % 4 != 3:
            for k in (0, 1, 2, 2.5, 3):
                if r.random() < lead: i = int(np.clip(i + r.integers(-2, 3), 0, 7)); ev.append((bell(note(24 + sc[i]) , 1.6), o + k * b, .2))
    return loop(ev, bars * 4 * b, 1)
save('music_camp', calm(5, 72, 16, [(0, 3, 7), (-4, 0, 3), (3, 7, 10), (-2, 2, 5)], .55), .5)
save('music_title', calm(11, 60, 16, [(0, 3, 7), (-4, 0, 3), (-7, -4, 0), (-2, 2, 5)], .4), .55)
for f in sorted(os.listdir('audio')):
    if f.endswith('.wav'):
        w = wave.open('audio/' + f); x = np.frombuffer(w.readframes(w.getnframes()), '<i2') / 32768; print(f'{f:20s} {len(x)/R:6.2f}s peak {abs(x).max():.2f} rms {np.sqrt((x**2).mean()):.3f}')
