"""產生 models/*.glb：用隱式曲面（SDF）平滑融合成形，再轉網格，烘焙凹縫陰影到頂點色。需要 numpy。
執行：python tools/make_models.py [單位代號 ...]，不加代號就全部重做。顏色與外形種類讀自 scripts/data.gd。
每個檔案是一組有名字的節點（torso、head、arm_r、fore_r……），關節動作在 scripts/figure.gd。
頂點色 = 線性顏色，alpha = 發光；UV = 金屬度、粗糙度。角色朝 -z。"""
import json, math, os, re, struct, sys
from concurrent.futures import ProcessPoolExecutor
import numpy as np

# ---------- 形狀：每個形狀是 (距離函式, 範圍) ----------
V = lambda *a: np.array(a, np.float32)
def rotm(r):
    x, y, z = r; cx, sx, cy, sy, cz, sz = math.cos(x), math.sin(x), math.cos(y), math.sin(y), math.cos(z), math.sin(z)
    return (np.array([[cy, 0, sy], [0, 1, 0], [-sy, 0, cy]]) @ np.array([[1, 0, 0], [0, cx, -sx], [0, sx, cx]]) @ np.array([[cz, -sz, 0], [sz, cz, 0], [0, 0, 1]])).astype(np.float32)
ln = lambda p: np.sqrt((p * p).sum(-1))
def ell(c, r, rot=None):
    c, r = V(*c), V(*r); m = rotm(rot) if rot else None
    def f(p):
        q = p - c
        if m is not None: q = q @ m
        a = ln(q / r); return a * (a - 1) / np.maximum(ln(q / (r * r)), 1e-6)
    R = r if m is None else np.full(3, r.max()); return f, c - R, c + R
def cap(a, b, ra, rb=None):
    a, b = V(*a), V(*b); rb = ra if rb is None else rb; ab = b - a; L = max(float(ab @ ab), 1e-9); m = max(ra, rb)
    def f(p):
        t = np.clip(((p - a) @ ab) / L, 0, 1); return ln(p - a - t[..., None] * ab) - (ra + (rb - ra) * t)
    return f, np.minimum(a, b) - m, np.maximum(a, b) + m
def cone(a, b, ra, rb, rnd=0.0, sz=1.0, fold=0, amp=0.0):
    """平頭圓台；fold/amp 是布料皺褶的數量與深度，越往 b 越深"""
    a, b = V(*a), V(*b); ab = b - a; H = float(np.sqrt(ab @ ab)); ax = ab / H; m = max(ra, rb) + amp
    def f(p):
        q = (p - a) * V(1, 1, 1 / sz); h = q @ ax; rad = q - h[..., None] * ax; r = ln(rad); t = np.clip(h / H, 0, 1)
        R = ra + (rb - ra) * t
        if fold: R = R + amp * t * np.sin(np.arctan2(q[..., 0], q[..., 2]) * fold + np.sin(t * 5) * .5)
        s = 1 / math.sqrt(1 + ((rb - ra) / H) ** 2); dx = (r - R) * s + rnd; dy = np.abs(h - H / 2) - H / 2 + rnd
        return np.minimum(np.maximum(dx, dy), 0) + np.sqrt(np.maximum(dx, 0) ** 2 + np.maximum(dy, 0) ** 2) - rnd
    return f, np.minimum(a, b) - m, np.maximum(a, b) + m
def box(c, h, rnd=0.01, rot=None):
    c, h = V(*c), V(*h); m = rotm(rot) if rot else None
    def f(p):
        q = p - c
        if m is not None: q = q @ m
        q = np.abs(q) - h + rnd; return ln(np.maximum(q, 0)) + np.minimum(q.max(-1), 0) - rnd
    R = h if m is None else np.abs(m) @ h; return f, c - R, c + R
def tor(c, R, r, rot=None, sz=1.0, flat=1.0):
    """水平圓環；sz 壓扁前後，flat 拉高截面"""
    c = V(*c); m = rotm(rot) if rot else None
    def f(p):
        q = p - c
        if m is not None: q = q @ m
        a = np.sqrt(q[..., 0] ** 2 + (q[..., 2] / sz) ** 2) - R; return np.sqrt(a * a + (q[..., 1] / flat) ** 2) - r
    e = R + r; return f, c - max(e, r * flat), c + max(e, r * flat)
def both(a, b): return (lambda p: np.maximum(a[0](p), b[0](p))), np.maximum(a[1], b[1]), np.minimum(a[2], b[2])
def cut(a, b): return (lambda p: np.maximum(a[0](p), -b[0](p))), a[1], a[2]
def shell(a, t): return (lambda p: np.abs(a[0](p)) - t), a[1] - t, a[2] + t
def mir(a):
    f, lo, hi = a; m = max(abs(lo[0]), abs(hi[0]))
    return (lambda p: f(p * V(1, 1, 1) if False else np.concatenate([np.abs(p[..., :1]), p[..., 1:]], -1))), V(-m, lo[1], lo[2]), V(m, hi[1], hi[2])
def spline(pts, r):
    return [cap(pts[i], pts[i + 1], r[i], r[i + 1]) for i in range(len(pts) - 1)]

# ---------- 材質 (顏色, 金屬, 粗糙, 發光) ----------
def rgb(h): return np.array([int(h[i:i + 2], 16) / 255 for i in (0, 2, 4)])
def mix(a, b, t): return ''.join('%02x' % int(255 * v + .5) for v in np.clip(rgb(a) * (1 - t) + rgb(b) * t, 0, 1))
dk = lambda h, t: mix(h, '0b0810', t); lt = lambda h, t: mix(h, 'fff6e6', t)
STEEL, DSTEEL, GOLD = ('aeb6c2', .85, .34, 0), ('5e6470', .8, .42, 0), ('d9a441', .85, .32, 0)
LEATH, DLEATH, BONE, BLACK = ('6b4629', 0, .7, 0), ('3d281a', 0, .75, 0), ('e6dcc0', 0, .6, 0), ('120e14', 0, .5, 0)
WHITE, WOOD, FUR = ('f4efe4', 0, .4, 0), ('6e4a2c', 0, .75, 0), ('6a5340', 0, 1, 0)
C = lambda h, r=.85: (h, 0, r, 0)
G = lambda h, g=.6: (h, 0, .5, g)

class Part:
    def __init__(s, parent, pivot, cell=.012): s.parent, s.pivot, s.cell, s.pr, s.sheets = parent, V(*pivot), cell, [], []
    def add(s, shape, mat, k=.0): s.pr.append((shape, mat, k, 0)); return s
    def many(s, shapes, mat, k=.02):
        for x in shapes: s.add(x, mat, k)
        return s
    def sub(s, shape, mat=None, k=.01): s.pr.append((shape, mat, k, 1)); return s
    def sheet(s, P, mat): s.sheets.append((np.asarray(P, np.float32), mat)); return s

def field(part, p, want=False):
    d = np.full(p.shape[:-1], 9.0, np.float32); m = np.zeros(p.shape[:-1], np.int32)
    for i, (sh, mat, k, sub) in enumerate(part.pr):
        e = sh[0](p).astype(np.float32)
        if sub:
            e = -e
            if want and mat is not None: m = np.where(e > d - .004, i, m)
            if k > 0: h = np.clip(.5 - .5 * (d - e) / k, 0, 1); d = d + (e - d) * h + k * h * (1 - h)
            else: d = np.maximum(d, e)
        else:
            if want: m = np.where(e < d, i, m)
            if k > 0: h = np.clip(.5 + .5 * (d - e) / k, 0, 1); d = d + (e - d) * h - k * h * (1 - h)
            else: d = np.minimum(d, e)
    return (d, m) if want else d

def mesh(part):
    """surface nets：每個跨越表面的格子放一點，再沿格線補四邊形"""
    out = []
    if part.pr:
        c = part.cell; lo = np.min([x[0][1] for x in part.pr if not x[3]], 0) - c * 3; hi = np.max([x[0][2] for x in part.pr if not x[3]], 0) + c * 3
        n = np.ceil((hi - lo) / c).astype(int) + 1
        g = np.stack(np.meshgrid(*[lo[i] + np.arange(n[i], dtype=np.float32) * c for i in range(3)], indexing='ij'), -1).astype(np.float32)
        D = field(part, g); S = D < 0
        cnt = np.zeros(n - 1, np.int16); acc = np.zeros((*(n - 1), 3), np.float32)
        sl = lambda o: tuple(slice(o[i], n[i] - 1 + o[i]) for i in range(3))
        corners = [(a, b, e) for a in (0, 1) for b in (0, 1) for e in (0, 1)]
        for o in corners:
            for ax in range(3):
                if o[ax]: continue
                q = list(o); q[ax] = 1
                a, b = D[sl(o)], D[sl(q)]; x = (a < 0) != (b < 0); t = np.where(x, a / np.where(x, a - b, 1), 0)
                cnt += x; off = np.array(o, np.float32)
                for j in range(3): acc[..., j] += np.where(x, off[j] + (t if j == ax else 0), 0)
        has = cnt > 0; idx = np.full(cnt.shape, -1, np.int64); idx[has] = np.arange(has.sum())
        cell = np.argwhere(has); P = lo + (cell + acc[has] / cnt[has][:, None]) * c
        F = []
        for ax in range(3):
            u, v = (ax + 1) % 3, (ax + 2) % 3
            s0 = [slice(None)] * 3; s1 = [slice(None)] * 3; s0[ax] = slice(0, -1); s1[ax] = slice(1, None)
            A, B = S[tuple(s0)], S[tuple(s1)]; e = np.argwhere(A != B); e = e[(e[:, u] > 0) & (e[:, v] > 0) & (e[:, u] < n[u] - 1) & (e[:, v] < n[v] - 1)]
            fl = A[tuple(e.T)]
            def at(du, dv): q = e.copy(); q[:, u] -= du; q[:, v] -= dv; return idx[tuple(q.T)]
            a, b, d, f = at(1, 1), at(0, 1), at(0, 0), at(1, 0)
            q = np.stack([a, b, d, f], 1); q[~fl] = q[~fl][:, ::-1]; F += [q[:, [0, 1, 2]], q[:, [0, 2, 3]]]
        F = np.concatenate(F); P = P.astype(np.float32); eps = .004
        N = np.stack([field(part, P + V(*(eps * (i == j) for j in range(3)))) - field(part, P - V(*(eps * (i == j) for j in range(3)))) for i in range(3)], -1)
        N[ln(N) < 1e-5] = V(0, 1, 0); N /= np.maximum(ln(N)[:, None], 1e-6); P -= N * field(part, P)[:, None] * .8
        T = np.cross(N, np.where(np.abs(N[:, 1:2]) < .9, V(0, 1, 0), V(1, 0, 0))); T /= np.maximum(ln(T)[:, None], 1e-6); B = np.cross(N, T)
        Ms = [field(part, P - N * .001 + (T * x + B * y) * part.cell, True)[1] for x, y in ((0, 0), (.45, .2), (-.2, .45), (-.45, -.2), (.2, -.45))]
        ao = np.ones(len(P))
        for r, w in ((.02, .35), (.05, .35), (.10, .3)): ao -= w * np.clip(1 - field(part, P + N * r) / r, 0, 1)
        mats = [x[1] or LEATH for x in part.pr]
        out.append(pack(P, N, F, mats, Ms, np.clip(ao, .25, 1)))
    for G_, mat in part.sheets:
        h, w = G_.shape[:2]; du = np.gradient(G_, axis=0); dv = np.gradient(G_, axis=1); N = np.cross(du, dv); N /= np.maximum(ln(N)[..., None], 1e-6)
        z = ln(N) < .5  # 收成一點的地方算不出朝向，借整片的平均
        if z.any(): m = N[~z].mean(0); N[z] = m / max(np.linalg.norm(m), 1e-6)
        i = np.arange(h * w).reshape(h, w); a, b, d, e = i[:-1, :-1].ravel(), i[:-1, 1:].ravel(), i[1:, 1:].ravel(), i[1:, :-1].ravel()
        out.append(pack(G_.reshape(-1, 3), N.reshape(-1, 3), orient(G_.reshape(-1, 3), N.reshape(-1, 3), np.concatenate([np.stack([a, b, d], 1), np.stack([a, d, e], 1)])), [mat], [np.zeros(h * w, int)], np.ones(h * w)))
    n = 0; Ps, Ns, Cs, Us, Fs = [], [], [], [], []
    for P, N, Co, U, F in out: Ps.append(P); Ns.append(N); Cs.append(Co); Us.append(U); Fs.append(F + n); n += len(P)
    return np.concatenate(Ps) - part.pivot, np.concatenate(Ns), np.concatenate(Cs), np.concatenate(Us), np.concatenate(Fs)

def orient(P, N, F):
    n = np.cross(P[F[:, 1]] - P[F[:, 0]], P[F[:, 2]] - P[F[:, 0]]); return F if (n * N[F[:, 0]]).sum() > 0 else F[:, ::-1]

def pack(P, N, F, mats, Ms, ao):
    lin = np.array([np.append(rgb(m[0]) ** 2.2, m[3]) for m in mats]); pr = np.array([[m[1], m[2]] for m in mats])
    col = np.mean([lin[M] for M in Ms], 0); col[:, :3] *= (ao ** 1.1)[:, None]; return P, N, col, np.mean([pr[M] for M in Ms], 0), F

def glb(path, parts):
    names = list(parts); blob = b''; views, acc, meshes, nodes = [], [], [], []; tris = 0
    def put(a, kind, ct, **kw):
        nonlocal blob
        b = a.tobytes(); views.append({'buffer': 0, 'byteOffset': len(blob), 'byteLength': len(b)}); blob += b + b'\0' * (-len(b) % 4)
        acc.append({'bufferView': len(views) - 1, 'componentType': ct, 'count': len(a) if kind != 'SCALAR' else a.size, 'type': kind, **kw}); return len(acc) - 1
    for nme in names:
        pt = parts[nme]; par = parts[pt.parent].pivot if pt.parent else V(0, 0, 0)
        nd = {'name': nme, 'translation': [float(x) for x in pt.pivot - par]}
        if pt.pr or pt.sheets:
            P, N, Co, U, F = mesh(pt); tris += len(F); P = P.astype('<f4')
            a = {'POSITION': put(P, 'VEC3', 5126, min=P.min(0).tolist(), max=P.max(0).tolist()), 'NORMAL': put(N.astype('<f4'), 'VEC3', 5126),
                 'COLOR_0': put((np.clip(Co, 0, 1) * 65535).astype('<u2'), 'VEC4', 5123, normalized=True), 'TEXCOORD_0': put(U.astype('<f4'), 'VEC2', 5126)}
            meshes.append({'name': nme, 'primitives': [{'attributes': a, 'indices': put(F.astype('<u4').ravel(), 'SCALAR', 5125)}]}); nd['mesh'] = len(meshes) - 1
        kids = [names.index(k) for k in names if parts[k].parent == nme]
        if kids: nd['children'] = kids
        nodes.append(nd)
    js = json.dumps({'asset': {'version': '2.0'}, 'scene': 0, 'scenes': [{'nodes': [i for i, k in enumerate(names) if not parts[k].parent]}], 'nodes': nodes, 'meshes': meshes, 'accessors': acc, 'bufferViews': views, 'buffers': [{'byteLength': len(blob)}]}).encode()
    js += b' ' * (-len(js) % 4)
    open(path, 'wb').write(struct.pack('<III', 0x46546C67, 2, 28 + len(js) + len(blob)) + struct.pack('<II', len(js), 0x4E4F534A) + js + struct.pack('<II', len(blob), 0x004E4942) + blob)
    return tris

# ---------- 人形 ----------
HIP, SHY, ELY, HAY, HEAD = .84, 1.30, 1.05, .81, 1.54
def cloth_sheet(top, bottom, w0, w1, z0, z1, folds, amp, mat, part, ragged=0.0, curve=.05, rows=26, cols=34):
    P = np.zeros((rows, cols, 3)); r = np.random.default_rng(4).random(cols)
    for i in range(rows):
        t = i / (rows - 1)
        for j in range(cols):
            s = j / (cols - 1) * 2 - 1
            P[i, j] = (s * (w0 + (w1 - w0) * t), top + (bottom - top) * t + (ragged * r[j] * t ** 6), z0 + (z1 - z0) * t ** 1.3 - curve * s * s * (1 - t * .3) + amp * t * math.sin(s * folds + t * 1.5))
    part.sheet(P, mat)

PLATE = {'bloodknight': ('3b2c33', .8, .35, 0), 'champion': ('e0ac3c', .85, .28, 0)}  # 特別的盔甲顏色
def human(u):
    k, cls, c = u['look'], u['id'], u['color']; STEEL = PLATE.get(cls, globals()['STEEL'])
    kin = {'goblin': 'goblin', 'orc': 'orc'}.get(k, k); brute = k in ('brute', 'bull'); bone = k in ('skeleton', 'lich'); green = k in ('goblin', 'orc'); team0 = u['hero']
    w = 1.32 if brute else 1.18 if k == 'orc' else 1.12 if k in ('barbarian', 'demon') else .92 if k in ('goblin', 'rogue', 'hood') else 1.0
    skin = {'goblin': '86a844', 'orc': '64894f', 'brute': mix(c, 'e0b890', .35), 'bull': '7b4a34', 'demon': c, 'hood': '2a2230', 'robe': '9fae8c', 'monk': 'c98f63', 'barbarian': 'd9a27c', 'warlock': 'b9a0b8', 'rogue': 'd2a07c'}.get(k, 'e0b08c')
    if cls in ('troll', 'golem', 'gargoyle'): skin = c
    if cls == 'reaper': skin = 'd8d2bc'
    if cls not in ('champion', 'golem', 'gargoyle'): c = mix(c, '6b5a4c', .22)
    SK, CL, DP, LG = C(skin, .6), C(c), C(dk(c, .45)), C(lt(c, .22))
    if k == 'cleric': CL, DP, LG = C('efe7d6'), C('c9b88f'), C('f8f3e8')
    if bone: SK = BONE
    robe = k in ('wizard', 'cleric', 'warlock', 'robe', 'lich'); bare = k in ('barbarian', 'brute', 'bull', 'demon'); bare_arm = bare or bone or green or k == 'monk'
    plate = k == 'fighter' or cls == 'warden'
    parts = {}; sx = .215 * w; lx = .105 * w
    # 腿
    lw = w * (.72 if robe else 1)
    leg = Part('', (lx, .82, 0)); shin = Part('leg_r', (lx, .45, -.005))
    if bone:
        leg.add(cap((lx, .80, 0), (lx, .47, 0), .026, .024), SK).add(ell((lx, .80, 0), (.04, .04, .04)), SK, .02).add(ell((lx, .47, 0), (.04, .035, .04)), SK, .02)
        shin.add(cap((lx, .44, 0), (lx, .08, 0), .026, .02), SK).add(cap((lx + .025, .42, .015), (lx + .02, .10, .01), .011), SK).add(box((lx, .035, -.05), (.035, .03, .1), .025), SK, .02)
    else:
        th = SK if bare else (CL if robe else DP)
        leg.add(cap((lx, .80, 0), (lx * 1.05, .47, -.005), .092 * lw, .062 * lw), th).add(ell((lx * 1.1, .68, -.03), (.07 * lw, .13, .07 * lw)), th, .04)
        if k == 'monk': leg.add(cone((lx, .82, 0), (lx * 1.05, .42, 0), .09, .115, .03, 1, 7, .012), CL, .02)
        hoof = k in ('bull', 'demon')
        sh = SK if hoof or k in ('brute', 'monk') else (STEEL if plate or k == 'cleric' else LEATH)
        shin.add(cap((lx * 1.05, .45, -.005), (lx * 1.08, .11, .01), .062 * lw, .043 * lw), sh).add(ell((lx * 1.08, .33, .03), (.05 * lw, .11, .055 * lw)), sh, .03)
        if k == 'monk': shin.many([tor((lx * 1.08, y, .008), .05, .013, (.15 * (-1) ** i, 0, 0)) for i, y in enumerate((.14, .19, .24, .29))], C('d8c8a8'), .008)
        elif hoof: shin.add(cone((lx * 1.08, .10, -.01), (lx * 1.08, 0, -.03), .052, .078, .012), BLACK).add(tor((lx * 1.08, .13, 0), .05, .03), FUR, .02)
        else:
            shin.add(tor((lx * 1.07, .385, .0), .062 * lw, .017, None, 1, 1.5), GOLD if k in ('fighter', 'cleric') else DLEATH, .006)
            if plate or k == 'cleric': shin.add(ell((lx * 1.06, .45, -.05), (.052, .062, .035)), STEEL, .006).add(cap((lx * 1.07, .38, -.065), (lx * 1.08, .14, -.045), .012), GOLD, .01)
            else: shin.many([tor((lx * 1.08, y, .01), .052 * lw, .009) for y in (.18, .27)], DLEATH, .004)
        if not hoof:
            toe = SK if k in ('monk', 'brute') else sh
            shin.add(ell((lx * 1.1, .055, .015), (.055 * lw, .06, .065)), toe, .02).add(cap((lx * 1.1, .045, 0), (lx * 1.18, .036, -.12), .05 * lw, .042 * lw), toe, .03).sub(box((lx, -.05, 0), (.3, .05, .4), 0), BLACK, .004)
    parts['leg_r'], parts['shin_r'] = leg, shin
    # 軀幹
    t = Part('', (0, HIP, 0)); bz = .115 * (1.15 if brute else 1)
    if k == 'skeleton' or k == 'lich':
        t.add(cap((0, .84, .03), (0, 1.38, .02), .026, .022), SK).many([ell((0, .86 + i * .055, .045), (.033, .017, .03)) for i in range(10)], SK, .01)
        t.add(mir(ell((.07, .85, 0), (.075, .06, .055), (0, 0, .5))), SK, .02).sub(mir(ell((.075, .86, -.03), (.03, .03, .05))), BLACK)
        t.many([both(tor((0, 1.27 - i * .055, 0), .135 - abs(i - 1.5) * .012, .0125, (.22, 0, 0), .78, 1.3), box((0, 1.2, 0), (.3, .3, .3), 0)) for i in range(5)], SK, .006).add(cap((0, 1.30, -.10), (0, 1.10, -.115), .017), SK, .01).add(mir(cap((.02, 1.32, -.08), (sx, 1.31, 0), .015)), SK, .01)
    else:
        top = SK if bare else CL
        t.add(ell((0, .87, 0), (.145 * w, .095, .11 * w)), (CL if robe or k == 'monk' else DP) if not bare else LEATH).add(cap((0, .92, 0), (0, 1.10, 0), .115 * w, .13 * w), top, .05)
        t.add(ell((0, 1.18, 0), (.185 * w, .155, bz * w)), top, .05).add(mir(cap((.05, 1.31, .01), (sx * .92, 1.30, .005), .06 * w, .072 * w)), top, .05).add(mir(ell((sx * .86, 1.27, .004), (.075 * w, .085, .072 * w))), top, .05)
        t.add(cap((0, 1.30, .01), (0, 1.43, -.005), .062 * w, .055 * w), SK, .03)
        if bare or k == 'monk':
            t.add(mir(ell((.078 * w, 1.215, -.085 * w), (.085 * w, .062, .045))), top, .025)
            if cls == 'golem': pass
            elif not brute or cls == 'troll' or k == 'bull': t.many([mir(ell((.036 * w, y, -.10 * w - .012), (.034 * w, .028, .024))) for y in (.97, 1.03, 1.09)], top, .018)
            else: t.add(ell((0, 1.02, -.09), (.215, .19, .19)), SK, .05).sub(ell((0, .985, -.285), (.014, .018, .02)), C(dk(skin, .5)))
            if k == 'monk': t.add(both(shell(ell((0, 1.18, 0), (.20, .175, .135)), .008), box((-.10, 1.2, 0), (.14, .3, .3), .01, (0, 0, .35))), CL, .004).add(both(tor((0, 1.13, 0), .165, .02, (0, 0, .85), .72, 2), box((0, 1.15, 0), (.4, .4, .4))), C('8c2f22'), .004)
    # 腰帶與下身
    if k not in ('skeleton',) and not bone:
        t.add(tor((0, .935, 0), .125 * w if not robe else .152, .021, None, .86, 1.7), LEATH if not robe else C(dk(c, .55)) if k != 'cleric' else GOLD, .004)
        bzz = -.125 * w if not robe else -.156; t.add(box((0, .935, bzz), (.036, .034, .013), .008), GOLD, .003).sub(box((0, .935, bzz - .017), (.016, .015, .012), .003), BLACK, .003)
        if not robe and k != 'monk': t.add(mir(box((.115 * w, .895, -.075), (.032, .04, .026), .015, (0, -.7, 0))), DLEATH, .004)
    if robe:
        z = .84; hem = .10 if k != 'lich' else .16
        t.add(cone((0, .95, 0), (0, hem, 0), .15, .30, .012, .86, 11, .02), CL, .02)
        t.add(cone((0, hem + .035, 0), (0, hem - .004, 0), .295, .306, .008, .86, 11, .02), GOLD if k != 'lich' else C('6b3f8f'), .003)
        if k != 'lich': t.add(both(cone((0, .95, 0), (0, hem + .08, 0), .158, .298, .01, .87, 11, .019), box((0, .5, -.3), (.062, .55, .3), .004)), C(dk(c, .35)) if k != 'cleric' else C('b98a2f'), .003)
        if k == 'lich': t.add(cap((0, .92, .01), (0, 1.10, .01), .09, .075), C(dk(c, .2)), .03)
        if k == 'cleric': t.add(box((0, .62, -.225), (.012, .075, .02), .004, (.2, 0, 0)), WHITE, .002).add(box((0, .645, -.225), (.038, .012, .02), .004, (.2, 0, 0)), WHITE, .002)
        if k in ('lich', 'warlock', 'robe'): t.add(cone((0, 1.33, .01), (0, 1.04, 0), .10, .215 if k != 'lich' else .16, .02, .75, 9, .01), DP if k != 'lich' else C(dk(c, .2)), .01)
        if k == 'wizard': t.add(cone((0, 1.36, .01), (0, 1.17, 0), .085, .215, .02, .74, 8, .012), LG, .01).add(tor((0, 1.185, 0), .207, .011, None, .74), GOLD, .004)
    elif k == 'skeleton': t.add(cone((0, .90, 0), (0, .62, 0), .12, .17, .01, .8, 8, .02), C('5a4632'), .01).add(tor((0, .90, 0), .118, .018, None, .8, 1.5), DLEATH)
    elif k != 'monk':
        sk = LEATH if green or brute or bare else DP
        t.add(cone((0, .92, 0), (0, .66 if k != 'demon' else .60, 0), .122 * w, .175 * w, .01, .88, 9, .014), sk, .01)
        t.add(both(shell(cone((0, .94, 0), (0, .56, 0), .13 * w, .20 * w, .01, .88), .008), box((0, .78, -.25), (.055, .2, .25), .004)), CL if not bare else FUR, .003)
        if plate:
            t.many([mir(box((.125 * w, .80, -.075 * w), (.052, .095, .013), .012, (-.28, -.65, .08))), mir(box((.165 * w, .79, .02), (.013, .09, .06), .012, (0, 0, .2)))], STEEL, .003)
    if plate:
        t.add(both(ell((0, 1.17, -.005), (.205 * w, .19, .142 * w)), box((0, 1.17, 0), (.4, .155, .4), .01)), STEEL, .008).add(tor((0, 1.335, 0), .085, .02, None, .9), GOLD, .004)
        t.add(both(shell(ell((0, 1.17, -.005), (.205 * w, .19, .142 * w)), .007), box((0, 1.17, -.2), (.016, .155, .2), .002)), GOLD, .003).many([both(tor((0, y, 0), .16 * w, .009, None, .74), box((0, 1, -.2), (.3, .4, .25), 0)) for y in (1.01, 1.045)], DSTEEL, .003)
    if k == 'cleric': t.add(both(ell((0, 1.18, 0), (.2, .18, .135)), box((0, 1.22, 0), (.4, .13, .4), .01)), STEEL, .006).add(tor((0, 1.095, 0), .175, .011, None, .74), GOLD, .003).add(box((0, 1.2, -.135), (.012, .06, .01), .003), GOLD).add(box((0, 1.22, -.135), (.036, .012, .01), .003), GOLD)
    if k in ('rogue', 'ranger', 'hood') or (k == 'goblin' and cls != 'bomber'):
        vest = LEATH if k != 'hood' else DSTEEL
        t.add(both(ell((0, 1.15, 0), (.194 * w, .19, .128 * w)), box((0, 1.13, 0), (.4, .14, .4), .01)), vest if k != 'goblin' else CL, .008)
        t.add(both(shell(ell((0, 1.15, 0), (.2 * w, .2, .134 * w)), .009), box((0, 1.15, 0), (.026, .4, .4), .002, (0, 0, .75))), DLEATH, .003).add(box((.045, 1.15, -.138 * w), (.018, .018, .008), .004, (0, 0, .75)), GOLD, .002)
    if k == 'orc': t.add(both(ell((0, 1.14, 0), (.2 * w, .2, .135 * w)), box((0, 1.1, 0), (.4, .12, .4), .02)), LEATH if cls != 'warden' else STEEL, .008).many([mir(ell((.07 * w + .05 * (i % 2), 1.06 + .05 * (i // 2), -.128 * w), (.011, .011, .011))) for i in range(4)], STEEL)
    if k == 'barbarian': t.add(tor((0, 1.335, .02), .135, .05, (.12, 0, 0), .82, .8), FUR, .02).many([ell((.16 * math.sin(a), 1.31, .02 + .13 * math.cos(a)), (.035, .055, .03), (0, a, 0)) for a in np.arange(0, 6.2, .45)], FUR, .015).add(both(shell(ell((0, 1.13, 0), (.212, .24, .142)), .009), box((0, 1.12, 0), (.028, .4, .4), .002, (0, 0, -.75))), DLEATH, .003).add(ell((0, 1.13, -.15), (.034, .034, .012)), GOLD)
    if cls == 'bomber': t.add(ell((0, 1.16, .19), (.17, .17, .16)), C('2b2730', .4)).add(tor((0, 1.16, .19), .165, .014, (0, 0, 0)), DSTEEL).add(cap((0, 1.32, .2), (.03, 1.42, .22), .016, .01), C('c9b48a')).add(ell((.032, 1.44, .222), (.028, .034, .028)), G('ff8a2a', 1)).add(mir(cap((.09, 1.33, -.07), (.10, 1.02, -.11), .018)), LEATH, .01)
    if u['weapon'] == 'bow':
        t.add(cone((-.05, .98, .16), (.12, 1.36, .19), .042, .055, .01), LEATH, .005).many([cap((.09 + i * .02, 1.30, .185 + (i % 2) * .02), (.135 + i * .022, 1.47, .20 + (i % 2) * .02), .006) for i in range(4)], WOOD).many([box((.133 + i * .022, 1.455, .20 + (i % 2) * .02), (.004, .035, .016), .003, (0, i, -.3)) for i in range(4)], C('d9473a') if i_even(cls) else WHITE)
    # 各職業的細部：紋章、戰紋、飛刀、刺繡
    if k == 'fighter': t.add(shard((0, 1.27, -.148), (0, 1.10, -.150), .030, 4), GOLD, .004).add(ell((0, 1.20, -.160), (.017, .017, .014)), C('b3241c', .25), .002)
    if k == 'rogue': t.many([shard((-.075 + i * .052, 1.215 - i * .05, -.140), (-.050 + i * .052, 1.135 - i * .05, -.146), .011, 4) for i in range(3)], STEEL, .001).many([cap((-.080 + i * .052, 1.225 - i * .05, -.140), (-.090 + i * .052, 1.258 - i * .05, -.137), .007) for i in range(3)], BLACK, .001)
    if k == 'ranger': t.many([mir(cap((.012, 1.30 - i * .035, -.125), (.034, 1.285 - i * .035, -.118), .005)) for i in range(4)], C('d8c8a0'), .001)
    if k == 'wizard':
        for y, z_, s_ in ((.74, -.262, 1), (.52, -.290, .75), (.32, -.312, 1)): t.many([box((0, y, z_), (.034 * s_, .0055, .007), .002, (0, 0, a)) for a in (0, 1.047, 2.094)], GOLD, .001)
        t.many([ell((x, y, z_), (.007, .007, .007)) for x, y, z_ in ((.03, .64, -.272), (-.028, .60, -.276), (.025, .42, -.300), (-.03, .24, -.320))], GOLD, .001)
    if k == 'warlock': t.many([both(tor((0, y, z_), .026, .004, (1.45, 0, 0)), box((.01 * (-1) ** i, y - .008, z_), (.028, .03, .05), 0)) for i, (y, z_) in enumerate(((.76, -.260), (.60, -.280), (.44, -.299), (.28, -.316)))], G('c46bff', .9), .001).many([box((0, y, z_), (.004, .034, .006), .001) for y, z_ in ((.76, -.260), (.60, -.280), (.44, -.299), (.28, -.316))], G('c46bff', .9), .001)
    parts['torso'] = t
    # 手臂（畫右手，左手鏡射）
    a = Part('torso', (sx, SHY, 0)); f = Part('arm_r', (sx + .025, ELY, 0)); hx = sx + .035; ar = (1.25 if brute or k in ('barbarian', 'demon', 'orc') else 1) * w
    H = V(hx, HAY, -.01); am = SK if bare_arm else CL
    if bone:
        a.add(cap((sx, SHY, 0), (sx + .025, ELY, 0), .02), SK).add(ell((sx, SHY, 0), (.038,) * 3), SK, .015).add(ell((sx + .025, ELY + .01, 0), (.03,) * 3), SK, .015)
        f.add(cap((sx + .025, ELY, 0), H + V(0, .05, 0), .017, .014), SK).add(cap((sx + .045, ELY - .01, .01), H + V(.012, .05, .006), .009), SK)
    else:
        a.add(cap((sx, SHY - .005, 0), (sx + .025, ELY, 0), .055 * ar, .043 * ar), am).add(ell((sx + .012, SHY, 0), (.066 * ar, .07 * ar, .066 * ar)), am, .03)
        if bare_arm: a.add(ell((sx + .02, 1.18, -.02), (.047 * ar, .07, .047 * ar)), am, .02)
        f.add(cap((sx + .025, ELY, 0), H + V(0, .04, 0), .044 * ar, .031 * ar), am).add(ell((sx + .03, ELY - .06, -.005), (.045 * ar, .075, .045 * ar)), am, .02)
        if robe and k != 'cleric': f.add(cone((sx + .025, ELY + .04, 0), H + V(0, .07, 0), .045, .085, .01, 1, 7, .008), CL, .01).add(tor(H + V(0, .075, 0), .082, .009), GOLD if k != 'robe' else C('6f8f3f'), .003)
        elif k == 'monk' or k == 'demon': f.many([tor(H + V(-.003, .06 + i * .03, 0), .036 * ar, .012, (.2 * (-1) ** i, 0, 0)) for i in range(5)], C('d8c8a8') if k == 'monk' else DSTEEL, .008)
        else:
            br = STEEL if plate or k == 'cleric' else LEATH
            f.add(cone((sx + .028, ELY - .035, 0), H + V(0, .05, 0), .052 * ar, .040 * ar, .01), br, .005).many([tor(V(sx + .028, ELY - .05, 0) * (1 - q) + (H + V(0, .06, 0)) * q, (.054 - .012 * q) * ar, .008) for q in (0, 1)], GOLD if k in ('fighter', 'cleric') else DLEATH, .003)
    if plate or k == 'cleric' or k == 'lich':
        pm = STEEL if k != 'cleric' else GOLD
        a.add(both(ell((sx + .02, SHY + .005, 0), (.105 * w, .085, .10 * w)), box((sx + .02, SHY + .07, 0), (.3, .09, .3), .01)), pm, .004).add(both(shell(ell((sx + .02, SHY + .005, 0), (.105 * w, .085, .10 * w)), .008), box((sx + .02, SHY - .012, 0), (.3, .010, .3), 0)), GOLD if k != 'cleric' else STEEL, .002)
        a.add(both(ell((sx + .035, SHY - .055, 0), (.088 * w, .07, .085 * w)), box((sx + .035, SHY - .02, 0), (.3, .055, .3), .01)), pm, .003)
    elif k in ('orc', 'barbarian', 'brute'):
        a.add(both(ell((sx + .02, SHY + .01, 0), (.10 * w, .08, .098 * w)), box((sx + .02, SHY + .07, 0), (.3, .085, .3), .01)), LEATH if k != 'barbarian' else FUR, .008).many([cone((sx + .02 + .05 * i * w, SHY + .065 - .02 * i, 0), (sx + .04 + .10 * i * w, SHY + .16 - .045 * i, 0), .024, .002, .001) for i in (0, 1)], BONE, .008)
    elif k in ('rogue', 'ranger', 'hood', 'goblin'): a.add(both(ell((sx + .015, SHY, 0), (.082 * w, .078, .082 * w)), box((sx + .02, SHY + .06, 0), (.3, .075, .3), .01)), LEATH, .006)
    # 手：掌、四指握拳、拇指
    hs = .8 if bone else ar * (1.0 if not green else 1.15); hm = SK if not plate else DSTEEL
    if k in ('rogue', 'hood', 'ranger'): hm = DLEATH
    f.add(ell(H + V(0, .01, 0), (.026 * hs, .038 * hs, .036 * hs)), hm, .015).many([cap(H + V(.004, -.018 - .001 * i, -.03 + i * .0195) * V(1, 1, 1), H + V(-.024 * hs, -.03, -.03 + i * .0195), .0125 * hs) for i in range(4)], hm, .006).add(cap(H + V(-.012, .012, -.034), H + V(-.032 * hs, -.012, -.042), .013 * hs), hm, .008)
    if k in ('demon',) or cls in ('troll',): f.many([cone(H + V(-.02, -.035, -.03 + i * .02), H + V(-.03, -.085, -.035 + i * .022), .011, .001, 0) for i in range(4)], BLACK, .003)
    if cls == 'golem':  # 一塊塊岩石拼成，縫裡透光
        r_ = np.random.default_rng(6); RK, RD = (c, 0, .95, 0), (dk(c, .3), 0, .95, 0); heart = G('ffb347', .9)
        for i in range(30): an = r_.uniform(0, 6.28); yy = r_.uniform(.86, 1.36); t.add(box((math.sin(an) * .20, yy, math.cos(an) * .15), r_.uniform(.05, .11, 3), .02, tuple(r_.uniform(-.6, .6, 3))), (RK, RD)[i % 2], .01)
        t.add(ell((0, 1.17, -.21), (.055, .07, .04)), heart, .004).many([cap((0, 1.17, -.225), (.12 * math.cos(q_), 1.17 + .12 * math.sin(q_), -.215), .009) for q_ in (.6, 2.2, 3.6, 5.2)], heart, .004)
        a.add(box((sx + .03, SHY + .03, 0), (.12, .10, .12), .03, (.2, .3, -.2)), RK, .01).add(box((sx + .03, 1.18, 0), (.075, .07, .075), .02, (.3, .5, 0)), RD, .01)
        f.add(box((sx + .03, ELY - .08, 0), (.08, .10, .085), .02, (0, .4, .1)), RK, .01).add(box(H, (.075, .075, .085), .02, (.2, .2, 0)), RD, .01)
        leg.add(box((lx, .66, 0), (.09, .11, .095), .02, (.1, .3, 0)), RK, .01); shin.add(box((lx * 1.05, .28, 0), (.08, .12, .085), .02, (0, .3, .1)), RD, .01).add(box((lx * 1.08, .07, -.03), (.095, .07, .13), .02), RK, .01)
    if cls == 'cutpurse':  # 背上一大袋錢，袋口露出金幣
        t.add(ell((.03, 1.10, .20), (.17, .19, .15)), C('8a6a3c'), .01).add(cone((.03, 1.26, .20), (.03, 1.36, .21), .05, .09, .01), C('8a6a3c'), .02).add(tor((.03, 1.27, .20), .055, .014), LEATH).many([ell((.03 + .05 * math.cos(q_), 1.365, .21 + .05 * math.sin(q_)), (.03, .012, .03), (q_, 0, .4)) for q_ in range(6)], GOLD, .002)
    if k == 'barbarian': a.many([tor((sx + .016 + i * .004, 1.205 - i * .036, -.004), .058 * ar - i * .002, .007, (0, 0, .25), 1, 1.5) for i in range(3)], C('2b5878', .7), .001)  # 臂上的藍色戰紋
    parts['arm_r'], parts['fore_r'] = a, f
    heads(parts, u, k, cls, c, skin, SK, CL, DP, LG, w)
    # 披風
    if (k in ('fighter', 'rogue', 'ranger', 'cleric', 'warlock', 'hood', 'lich', 'wizard') or u['boss']) and k not in ('demon',):
        cp = Part('torso', (0, 1.33, .09 * w)); m = CL if k == 'fighter' else C('a83a2c') if k == 'cleric' else C('6d1f1a') if u['boss'] and k != 'lich' else DP
        cloth_sheet(1.345, .22 if not u['boss'] else .3, .15 * w, .30 * w, .10 * w, .30, 7, .03, m, cp, .09 if k in ('hood', 'lich') or u['boss'] else 0)
        parts['cape'] = cp
    if k == 'demon': wings(parts, 'torso', (.06, 1.28, .10), .62, C(dk(c, .3)), C(dk(c, .55)))
    if k in ('bull', 'demon') : parts['torso'].many(spline([(0, .90, .10), (0, .72, .22), (.05, .5, .30), (.12, .36, .36)], [.028, .022, .017, .012]), SK, .02).add(ell((.14, .32, .38), (.03, .05, .03)), FUR if k == 'bull' else BLACK, .01)
    weapon(parts, u, k, cls, c, H, sx)
    for n in ('leg', 'shin', 'arm', 'fore'): mirror(parts, n)
    return parts
i_even = lambda s: len(s) % 2 == 0

def mirror(parts, n):
    s = parts[n + '_r']; m = Part({'shin': 'leg_l', 'fore': 'arm_l'}.get(n, s.parent), s.pivot * V(-1, 1, 1), s.cell)
    fl = V(-1, 1, 1)
    def flip(sh):
        f, lo, hi = sh; return (lambda p: f(p * fl)), V(-hi[0], lo[1], lo[2]), V(-lo[0], hi[1], hi[2])
    m.pr = [(flip(a), b, c, d) for a, b, c, d in s.pr]; parts[n + '_l'] = m

def horn(p, pts, r, mat=BONE):
    for q in spline(pts, r): p.add(mir(q), mat, .008)

def heads(parts, u, k, cls, c, skin, SK, CL, DP, LG, w):
    STEEL = PLATE.get(cls, globals()['STEEL'])
    h = Part('torso', (0, 1.42, 0), .0085); y = HEAD; e = y + .012; big = 1.08 if k in ('brute', 'bull', 'goblin') else 1.0
    hair = C({'barbarian': '8a3f1b', 'fighter': '4a2f20', 'wizard': 'e8e4da', 'cleric': 'c99a4e', 'rogue': '2b211f', 'ranger': '7a4a26', 'monk': '211a1a'}.get(k, '2a2020'), 1)
    glow = {'demon': 'ffcf3a', 'skeleton': '6fdcff', 'lich': 'b46bff', 'hood': 'ff4a5a', 'robe': 'a8ff6a', 'warlock': 'e07bff'}.get(k)
    lips = C(mix(skin, 'a04038', .35), .6)
    if k in ('skeleton', 'lich'):
        h.add(ell((0, y + .03, .015), (.112, .118, .128)), SK).add(ell((0, y - .055, -.045), (.07, .06, .065)), SK, .03).add(mir(ell((.07, y - .015, -.075), (.035, .022, .04))), SK, .015)
        h.sub(mir(ell((.043, e, -.118), (.032, .034, .045))), BLACK, .012).sub(ell((0, y - .035, -.13), (.014, .024, .03)), BLACK, .006).sub(box((0, y - .08, -.10), (.05, .004, .04), .002), BLACK, .003).many([box(((i - 2.5) * .016, y - .08, -.103 + abs(i - 2.5) * .004), (.0065, .017, .008), .004) for i in range(6)], WHITE, .002)
        h.add(mir(ell((.043, e, -.093), (.013, .013, .013))), G(glow, 1)).add(cap((0, 1.40, .01), (0, y - .04, .02), .026), SK, .02)
    else:
        # 頭骨、下巴、顴骨、眉骨、鼻、耳、嘴
        jaw = .078 if k in ('goblin', 'warlock', 'rogue') else .10 if k in ('orc', 'brute', 'barbarian', 'demon') else .086
        h.add(ell((0, y + .025, .012), (.112 * big, .125, .128)), SK).add(ell((0, y - .055, -.03), (jaw * big, .072, .085)), SK, .05).add(cap((0, 1.40, .012), (0, y - .04, .012), .056 * w, .054 * w), SK, .03)
        h.add(mir(ell((.056 * big, y - .012, -.075), (.036, .026, .036))), SK, .025).add(ell((0, y - .105, -.085), (.03, .022, .025)), SK, .025)
        brow = .03 if k in ('orc', 'brute', 'demon', 'barbarian', 'goblin') else .019
        h.add(mir(cap((.018, y + .042, -.112), (.07 * big, y + .047, -.092), brow * .75)), SK, .02)
        h.sub(mir(ell((.043 * big, e, -.128), (.027, .019, .022))), None, .014)
        if k != 'bull':
            if k == 'goblin': h.many(spline([(0, y + .01, -.12), (0, y - .02, -.165), (0, y - .045, -.19)], [.016, .021, .015]), SK, .015)
            else: h.add(cap((0, y + .022, -.118), (0, y - .022, -.142), .011, .0175 if k not in ('orc', 'brute') else .026), SK, .012).add(mir(ell((.014, y - .027, -.13), (.012, .010, .013))), SK, .008)
            h.sub(cap((-.03 * big, y - .062, -.118), (.03 * big, y - .062, -.118), .0045), lips, .01).add(ell((0, y - .072, -.112), (.026, .0075, .012)), lips, .008)
        # 眼睛
        if glow: h.add(mir(ell((.043 * big, e, -.108), (.022, .015, .015))), G(glow, 1))
        else:
            h.add(mir(ell((.043 * big, e, -.103), (.021, .0175, .019))), WHITE if k not in ('orc', 'goblin', 'brute', 'bull') else C('f2d24a', .3)).add(mir(ell((.041 * big, e, -.1195), (.0122, .0140, .0055))), C({'wizard': '3d74c9', 'ranger': '3f8a4a', 'cleric': '4d8fb5'}.get(k, '4a2c1a') if k not in ('orc', 'goblin', 'brute', 'bull') else '1a1210', .15)).add(mir(ell((.043 * big, e + .0175, -.105), (.0245, .0125, .0205), (.12, 0, 0))), SK, .002).add(mir(cap((.021, e + .0065, -.1225), (.065 * big, e + .0055, -.107), .0034)), C(dk(skin, .6)), .001)
        if k in ('goblin', 'orc'):
            L = .20 if k == 'goblin' else .11
            h.many([mir(q) for q in (cap((.10, y, .01), (.10 + L * .6, y + .05, .03), .034, .024), cap((.10 + L * .6, y + .05, .03), (.10 + L, y + .10, .045), .024, .005))], SK, .02).sub(mir(cap((.125, y + .008, -.012), (.10 + L * .62, y + .052, .008), .014, .006)), C(dk(skin, .4)), .01)
            h.add(mir(cone((.032, y - .075, -.115), (.04, y - (.02 if k == 'orc' else .045), -.135), .0125, .002)), BONE, .003)
        elif k not in ('bull', 'brute'): h.add(mir(ell((.112, y - .002, .015), (.016, .032, .022))), SK, .012)
        # 眉毛
        if k in ('fighter', 'barbarian', 'wizard', 'cleric', 'rogue', 'ranger', 'monk'): h.add(mir(cap((.02, y + .046, -.127), (.068, y + .055, -.105), .0085, .005)), hair, .004)
    if k == 'fighter':
        hm = cut(ell((0, y + .035, .012), (.137, .155, .152)), box((0, y - .10, -.12), (.028, .13, .13), .01)); hm = cut(hm, box((0, y + .012, -.12), (.082, .024, .13), .008)); hm = both(cut(hm, ell((0, y - .02, 0), (.122, .16, .136))), box((0, y + .06, 0), (.4, .19, .4), .02))
        h.add(hm, STEEL).add(both(shell(ell((0, y + .035, .012), (.139, .157, .154)), .006), box((0, y + .16, 0), (.011, .12, .4), .002)), GOLD).add(both(shell(ell((0, y + .035, .012), (.138, .156, .153)), .007), box((0, y + .058, 0), (.4, .011, .4), .002)), GOLD)
        if cls == 'bloodknight':  # 全罩盔、縫裡的紅光、一對彎角
            h.add(both(ell((0, y - .01, -.01), (.128, .16, .15)), box((0, y - .06, -.1), (.2, .12, .12), .01)), STEEL, .004).add(mir(box((.045, e, -.148), (.03, .008, .02), .003, (0, -.25, .12))), G('ff2a2a', 1), .001).many([box((0, y - .055 - i * .025, -.158), (.05 - i * .01, .005, .012), .002) for i in range(3)], BLACK, .001)
            horn(h, [(.11, y + .10, .02), (.19, y + .14, .03), (.23, y + .24, .01), (.19, y + .33, -.03)], [.03, .024, .015, .003], ('2a1d1f', .1, .4, 0))
        else:
          for i in range(12): a = -.75 + i * .2; h.add(ell((0, y + .055 + .195 * math.cos(a), .012 + .19 * math.sin(a)), (.022, .062, .034), (a, 0, 0)), C('c73a2a', 1), .012)
    if k == 'barbarian':
        h.add(cut(ell((0, y + .045, .03), (.125, .122, .135)), box((0, y - .03, -.13), (.2, .10, .10), .03)), hair, .01).many([mir(cap((.09 - i * .035, y + .03, .11), (.11 - i * .04, y - .18 - .02 * (i % 2), .13), .036, .014)) for i in range(3)], hair, .02)
        h.add(ell((0, y - .10, -.085), (.075, .06, .052)), hair, .02).many([mir(cap((.05 - i * .025, y - .10, -.10), (.035 - i * .018, y - .21 - i * .015, -.11), .026, .008)) for i in range(3)], hair, .012).add(mir(cap((.006, y - .043, -.142), (.065, y - .07, -.115), .014, .007)), hair, .008).add(cap((0, y - .064, -.13), (0, y - .066, -.13), .012), lips)
        h.add(both(shell(ell((0, y + .045, .02), (.13, .125, .14)), .009), box((0, y + .085, 0), (.4, .022, .4), .004)), DSTEEL, .003).add(mir(cap((.118, y + .095, .015), (.15, y + .10, .015), .032, .026)), DSTEEL, .008); horn(h, [(.145, y + .10, .015), (.205, y + .13, .01), (.235, y + .20, 0), (.225, y + .275, -.01)], [.029, .024, .016, .003])
    if k in ('rogue', 'ranger', 'hood', 'warlock', 'robe'):
        hc = CL if k in ('rogue', 'ranger') else DP; r = .012
        o = ell((0, y + .02, .03), (.152, .168, .165)); hd = cut(cut(o, ell((0, y - .01, -.005), (.126, .148, .15))), ell((0, y - .02, -.16), (.098, .125, .10)))
        h.add(hd, hc).add(cap((0, y + .12, .11), (0, y + .06, .235), .07, .012), hc, .05).add(cone((0, y - .09, .02), (0, 1.33, .02), .135, .20, .02, .85, 8, .01), hc, .03)
        h.add(both(shell(ell((0, y - .02, -.16), (.101, .128, .105)), .006), shell(ell((0, y + .02, .03), (.152, .168, .165)), .012)), GOLD if k != 'hood' else DSTEEL, .004)
        if k in ('rogue', 'hood'): h.add(both(ell((0, y - .065, -.028), (.108, .078, .115)), box((0, y - .08, -.1), (.3, .06, .2), .01)), C(dk(c, .6)) if k == 'rogue' else BLACK, .004).many([mir(cap((.09, y - .05 - i * .02, -.055), (0, y - .058 - i * .024, -.142), .004)) for i in range(2)], C(dk(c, .75)), .003)
        if k == 'ranger': h.add(cap((.10, y + .13, .02), (.16, y + .32, .10), .006), WHITE).add(ell((.145, y + .26, .075), (.008, .085, .028), (-.4, 0, -.3)), C('d9473a')).many([mir(cap((.05, y + .10, -.10), (.075, y + .02, -.105), .02, .008))], hair, .01)
        if k == 'warlock': horn(h, [(.09, y + .13, -.03), (.145, y + .20, -.01), (.165, y + .28, .05), (.13, y + .34, .10)], [.027, .021, .014, .003], ('3a2a35', .1, .45, 0)); h.add(ell((0, y + .085, -.128), (.014, .02, .01)), G('e07bff', 1))
    if k == 'wizard':
        h.add(cone((0, y + .075, .01), (0, y + .092, .01), .265, .255, .008), CL).add(cone((0, y + .085, .012), (0, y + .22, .02), .125, .088, .01), CL, .03).many(spline([(0, y + .20, .02), (.005, y + .32, .035), (.015, y + .41, .08), (.03, y + .455, .15)], [.09, .058, .034, .008]), CL, .03)
        h.many([tor((0, y + .215 + i * .055, .024 + i * .006), .087 - i * .016, .008, (-.1 * i, 0, .12 * (-1) ** i)) for i in range(2)], CL, .01).add(tor((0, y + .108, .012), .123, .014, None, 1, 1.5), GOLD, .003).add(tor((0, y + .083, .01), .258, .008), GOLD, .003).add(ell((0, y + .115, -.12), (.022, .022, .014)), G('6fc4ff', .8), .002)
        h.add(ell((0, y - .085, -.075), (.082, .055, .06)), hair, .02).many([mir(cap((.055 - i * .02, y - .09, -.095), (.03 - i * .013, y - .28 - .05 * i, -.13 - .01 * i), .032, .007)) for i in range(4)], hair, .014).add(mir(cap((.005, y - .042, -.146), (.075, y - .085, -.125), .015, .006)), hair, .008).many([mir(cap((.10, y + .05, .04), (.105, y - .11, .06), .035, .02))], hair, .02)
    if k == 'cleric':
        h.add(cut(ell((0, y + .035, .025), (.128, .135, .145)), box((0, y - .06, -.14), (.2, .125, .105), .03)), hair, .01).many([mir(cap((.095 - i * .03, y, .08), (.105 - i * .035, y - .15, .095), .045, .02)) for i in range(3)], hair, .02).many([mir(cap((.01 + i * .03, y + .13, -.07), (.05 + i * .026, y + .065, -.115 + i * .012), .026, .012)) for i in range(3)], hair, .012)
        h.add(both(shell(ell((0, y + .035, .02), (.132, .14, .15)), .007), box((0, y + .095, 0), (.4, .014, .4), .003)), GOLD, .003).add(ell((0, y + .10, -.13), (.016, .024, .01)), G('ffe9a0', .8)).add(tor((0, y + .10, .17), .165, .0085, (math.pi / 2, 0, 0)), G('ffe08a', .9)).many([cap((.165 * math.sin(a), y + .10 + .165 * math.cos(a), .17), (.205 * math.sin(a), y + .10 + .205 * math.cos(a), .17), .007, .002) for a in np.arange(-2, 2.01, .5)], G('ffe08a', .9), .002)
    if k == 'monk':
        h.add(both(shell(ell((0, y + .03, .012), (.117, .13, .133)), .008), box((0, y + .083, 0), (.4, .017, .4), .003)), C('b03a28'), .002).many([cap((.02, y + .083, .135), (.05 + .05 * i, y - .07 - .04 * i, .19), .014, .010) for i in (0, 1)], C('b03a28'), .006)
        h.add(both(ell((0, y + .03, .014), (.115, .129, .131)), box((0, y + .12, .06), (.4, .10, .13), .02)), hair, .004).add(ell((0, y + .175, .035), (.042, .038, .042)), hair, .02).add(tor((0, y + .148, .03), .028, .010), C('b03a28'), .003).many([ell((.125 * math.sin(a), 1.355 - .035 * math.cos(a), -.10 * math.cos(a) - .01), (.021,) * 3) for a in np.arange(-2.6, 2.7, .33)], C('5b2f1c', .35), .002)
    if k == 'goblin':
        if cls == 'shaman': h.add(tor((0, y + .085, .012), .112, .014, None, 1.12, 1.4), LEATH, .003).many([ell(((i - 3) * .045, y + .21 - abs(i - 3) * .016, .012), (.016, .105, .007), (0, 0, -(i - 3) * .26)) for i in range(7)], C('d9473a')).many([ell(((i - 3) * .058, y + .285 - abs(i - 3) * .024, .010), (.011, .035, .008), (0, 0, -(i - 3) * .26)) for i in range(7)], C('f0c24a')).add(mir(cap((.05, y - .02, -.112), (.08, y - .035, -.09), .006)), WHITE, .002)
        elif cls == 'archer': h.add(cut(ell((0, y + .045, .02), (.128, .13, .145)), box((0, y - .05, -.02), (.3, .11, .3), .02)), C('5c6b2a'), .006).add(cap((0, y + .15, .06), (0, y + .13, .20), .05, .01), C('5c6b2a'), .03)
        elif cls == 'bomber': h.add(mir(tor((.045, e, -.115), .028, .009, (math.pi / 2, 0, 0))), GOLD).add(mir(ell((.045, e, -.112), (.026, .026, .006))), G('ffb347', .5)).add(both(shell(ell((0, y + .02, .012), (.125, .132, .135)), .008), box((0, e, .03), (.4, .013, .13), .002)), DLEATH, .002)
        else: h.add(cut(ell((0, y + .05, .015), (.13, .125, .14)), box((0, y - .045, -.02), (.3, .11, .3), .01)), LEATH, .004).add(cone((0, y + .165, .015), (0, y + .23, .015), .022, .002), DSTEEL, .006)
    if cls == 'cutpurse': h.add(both(shell(ell((0, y + .012, .005), (.125, .13, .135)), .009), box((0, e, -.05), (.4, .03, .3), .004)), C('7a1f24'), .003)
    if cls == 'golem': h.add(box((0, y + .02, 0), (.13, .13, .13), .03, (0, .1, 0)), (c, 0, .95, 0), .01).add(box((0, y + .075, -.09), (.12, .035, .06), .015), (dk(c, .3), 0, .95, 0), .01).add(box((0, y - .085, -.05), (.10, .05, .10), .02), (dk(c, .25), 0, .95, 0), .006).add(box((.07, y + .15, .02), (.05, .04, .06), .015, (.2, .4, .3)), (dk(c, .15), 0, .95, 0), .01).add(mir(ell((.052, e - .012, -.135), (.026, .016, .014))), G('ffb347', 1), .002)
    if cls in ('archmage', 'phantom'): h.add(mir(ell((.043, e, -.115), (.025, .015, .014))), G('8fd0ff', 1), .001)
    if cls == 'reaper': h.add(ell((0, y + .01, -.02), (.09, .11, .10)), BONE).sub(mir(ell((.038, e, -.118), (.027, .03, .035))), BLACK, .008).sub(ell((0, y - .035, -.12), (.012, .02, .025)), BLACK, .004).add(mir(ell((.038, e, -.095), (.012, .012, .012))), G('8fd0ff', 1)).many([box(((i - 2) * .016, y - .075, -.108), (.0065, .017, .008), .004) for i in range(5)], WHITE, .002)
    if k == 'orc' and u['boss']:  # 督軍：角盔與紅纓
        h.add(cut(cut(ell((0, y + .04, .012), (.142, .15, .152)), box((0, y - .06, -.13), (.09, .13, .12), .01)), box((0, y - .15, 0), (.4, .11, .4), 0)), DSTEEL, .002).add(both(shell(ell((0, y + .04, .012), (.143, .151, .153)), .007), box((0, y + .07, 0), (.4, .014, .4), .002)), GOLD, .002).many([ell((0, y + .17 + .05 * math.cos(q_), .02 + .15 * math.sin(q_)), (.02, .075, .036), (q_, 0, 0)) for q_ in np.arange(-.6, 1.6, .22)], C('b3241c', 1), .01)
        horn(h, [(.125, y + .08, .01), (.20, y + .11, 0), (.25, y + .20, -.02), (.23, y + .30, -.05)], [.034, .028, .018, .003])
    elif k == 'orc':
        if cls == 'warden': h.add(cut(cut(ell((0, y + .035, .012), (.142, .15, .152)), box((0, y - .06, -.13), (.066, .13, .12), .01)), box((0, y - .15, 0), (.4, .09, .4), 0)), STEEL, .002).add(cone((0, y + .17, .01), (0, y + .30, .02), .024, .003), GOLD, .01).add(both(shell(ell((0, y + .035, .012), (.143, .151, .153)), .007), box((0, y + .06, 0), (.4, .012, .4), .002)), GOLD, .002)
        else: h.many([ell((0, y + .15 + .035 * math.cos(a), .01 + .13 * math.sin(a)), (.017, .055, .034), (a, 0, 0)) for a in np.arange(-.9, 1.7, .25)], C('1d1518', 1), .012).many([mir(tor((.17 + .02 * i, y + .035 + .02 * i, .025), .013, .0035, (0, .4, 0))) for i in range(2)], GOLD)
    if k == 'brute' and cls != 'golem':
        h.add(mir(cone((.05, y - .08, -.105), (.066, y - .005, -.14), .019, .003)), BONE, .004).add(mir(ell((.122, y, .01), (.02, .032, .02))), SK, .01)
        if u['boss']: h.add(cone((0, y + .085, .01), (0, y + .15, .01), .122, .138, .006), GOLD).sub(cone((0, y + .10, .01), (0, y + .2, .01), .108, .126, .002), BLACK, .003).many([cone((.128 * math.sin(a), y + .14, .01 + .128 * math.cos(a)), (.14 * math.sin(a), y + .215, .01 + .14 * math.cos(a)), .022, .003) for a in np.arange(0, 6.2, 2 * math.pi / 8)], GOLD, .006).add(ell((0, y + .118, -.122), (.02, .02, .012)), G('ff4a3a', .6))
        else: h.many([cap((.02 * i, y + .13, .02 + .03 * abs(i)), (.05 * i, y + .24 - .02 * abs(i), .08), .022, .005) for i in range(-2, 3)], C(dk(c, .6), 1), .015)
    if k == 'bull':
        h.add(cap((0, y - .01, -.09), (0, y - .06, -.20), .074, .06), SK, .04).add(ell((0, y - .065, -.225), (.056, .042, .035)), C('3f251b', .5), .02).sub(mir(ell((.024, y - .055, -.262), (.012, .010, .015))), BLACK, .006).add(tor((0, y - .10, -.25), .026, .006, (math.pi / 2, 0, 0)), GOLD)
        h.add(mir(cap((.11, y + .01, .02), (.21, y - .01, .04), .028, .012)), SK, .015).many([ell((.05 * math.sin(a), y + .12 + .02 * math.cos(a * 2), -.04 + .03 * a), (.05, .045, .05)) for a in range(5)], C('3f251b', 1), .03); horn(h, [(.09, y + .09, 0), (.19, y + .11, -.01), (.265, y + .16, -.05), (.28, y + .26, -.10)], [.038, .034, .024, .004])
    if k == 'demon': horn(h, [(.07, y + .12, -.03), (.13, y + .20, .01), (.17, y + .30, .03), (.14, y + .40, -.02)], [.034, .027, .018, .003], ('2a1d1f', .1, .4, 0)); h.many([mir(cone((.10, y + .01, .02), (.21, y + .07, .06), .026, .003))], SK, .01).add(mir(cone((.03, y - .058, -.122), (.032, y - .095, -.128), .0075, .001)), BONE).many([cone((0, y + .13 - i * .035, .06 + i * .045), (0, y + .20 - i * .04, .11 + i * .055), .02, .002) for i in range(4)], ('2a1d1f', .1, .4, 0), .008)
    if k == 'lich':
        h.add(cone((0, y + .085, .015), (0, y + .125, .015), .118, .122, .005, 1.1), GOLD).many([cone((.118 * math.sin(a), y + .11, .015 + .13 * math.cos(a)), (.135 * math.sin(a), y + (.27 if i % 2 == 0 else .20), .015 + .148 * math.cos(a)), .017, .002) for i, a in enumerate(np.arange(0, 6.2, math.pi / 5))], GOLD, .004).add(ell((0, y + .105, -.117), (.018, .022, .01)), G('b46bff', 1)).add(cone((0, y - .06, .06), (0, 1.33, .03), .10, .19, .02, .8, 8, .012), C(dk(c, .2)), .01)
    if k == 'skeleton': h.add(cut(cut(ell((0, y + .045, .015), (.13, .128, .145)), box((0, y - .055, 0), (.3, .10, .3), 0)), ell((.09, y + .13, -.06), (.03, .03, .05))), ('7a6650', .7, .6, 0), .002).add(both(shell(ell((0, y + .045, .015), (.133, .131, .148)), .008), box((0, y + .058, 0), (.4, .011, .4), .002)), ('5a4632', .7, .6, 0), .002)
    parts['head'] = h

def wings(parts, parent, at, size, mem, boneM):
    for sx, n in ((1, 'wing_r'), (-1, 'wing_l')):
        p = Part(parent, (at[0] * sx, at[1], at[2])); o = V(at[0] * sx, at[1], at[2]); s = size
        J = [o, o + V(.42 * sx, .42, .10) * s, o + V(1.15 * sx, .62, .22) * s]; tips = [J[2], o + V(1.05 * sx, -.12, .26) * s, o + V(.70 * sx, -.42, .22) * s, o + V(.32 * sx, -.52, .14) * s, o + V(.02 * sx, -.42, .04) * s]
        p.many(spline(J, [.035 * s + .008, .028 * s + .004, .008]), boneM, .01)
        for q in tips[1:4]: p.many(spline([J[1], (J[1] + q) / 2 + V(.05 * sx, .04, .02) * s, q], [.016, .012, .004]), boneM, .008)
        p.add(cone(J[1], J[1] + V(.02 * sx, .14, -.02) * s, .02, .002), BONE)
        ring = tips; seg = 9
        for a in range(len(ring) - 1):
            A, B = ring[a], ring[a + 1]; P = np.zeros((10, seg, 3)); root = J[1] if a < 3 else o * .5 + J[1] * .5
            for i in range(10):
                t = i / 9
                for j in range(seg):
                    q = j / (seg - 1); e = A * (1 - q) + B * q; e = e + (root - e) * .22 * math.sin(math.pi * q); v = root + (e - root) * t; v = v + V(0, 0, .06) * math.sin(math.pi * q) * t * s; P[i, j] = v
            p.sheet(P, mem)
        P = np.zeros((8, 8, 3))
        for i in range(8):
            for j in range(8): P[i, j] = (o + (J[1] - o) * i / 7) * (1 - j / 7) + (tips[4] + (tips[3] - tips[4]) * i / 7) * (j / 7)
        p.sheet(P, mem); parts[n] = p

def weapon(parts, u, k, cls, c, H, sx):
    wn = u['weapon']; el = {'fire': 'ff7a2a', 'cold': '7fd4ff', 'bolt': 'b7a2ff', 'poison': '9be04a', 'holy': 'ffe08a', 'dark': 'c063e8'}.get(u['elem'], lt(c, .4))
    def blade(p, o, L, wd, mat, th=.011): p.add(both(box(o + V(0, 0, -L / 2 - .06), (th, wd, L / 2), .004), (lambda q, o=o: (np.abs(q[..., 1] - o[1]) * 1.0 + np.maximum(-(q[..., 2] - o[2]) - L * .86, 0) * wd / (L * .14 + .06) - wd) * .7, V(-9, -9, -9), V(9, 9, 9))), mat).sub(mir_at(box(o + V(th + .002, 0, -L * .42 - .06), (.005, wd * .22, L * .36), .003), o[0]), None, .002)
    if wn:
        p = Part('fore_r', H, .0085); o = H
        if wn == 'sword':
            fire = k == 'demon'; L = .82 if u['hero'] or fire else .72
            blade(p, o, L, .036 if not fire else .055, STEEL if not fire else G('ff6a1f', .85)); p.add(cap(o + V(0, 0, .11), o + V(0, 0, -.05), .0155), LEATH).many([tor(o + V(0, 0, z), .0165, .004, (math.pi / 2, 0, 0)) for z in (.0, .03, .06, .09)], DLEATH, .002).many([cap(o + V(0, -.10, -.045), o + V(0, 0, -.06), .013, .018), cap(o + V(0, .10, -.045), o + V(0, 0, -.06), .013, .018)], GOLD, .008).add(ell(o + V(0, 0, .13), (.024, .024, .024)), GOLD, .004)
        elif wn == 'axe':
            p.add(cap(o + V(0, 0, .22), o + V(0, 0, -.62), .0175, .02), WOOD).many([tor(o + V(0, 0, z), .02, .006, (math.pi / 2, 0, 0)) for z in (-.04, 0, .04, .20, -.42)], DLEATH, .003); q = o + V(0, 0, -.55)
            for s in ((1, -1) if u['hero'] or u['boss'] else (-1,)): hd = both(cut(cut(ell(q + V(0, .11 * s, 0), (.022, .15, .17)), ell(q + V(0, .06 * s, .17), (.2, .105, .105))), ell(q + V(0, .06 * s, -.17), (.2, .105, .105))), box(q + V(0, .13 * s, 0), (.1, .13, .3), 0)); p.add(hd, STEEL, .004)
            if not (u['hero'] or u['boss']): p.add(cone(q, q + V(0, .13, 0), .024, .002), DSTEEL, .008)
            p.add(box(q, (.028, .035, .05), .01), DSTEEL, .004).add(cone(q + V(0, 0, -.05), q + V(0, 0, -.17), .02, .002), STEEL, .006)
        elif wn in ('mace', 'shield'):
            p.add(cap(o + V(0, 0, .14), o + V(0, 0, -.42), .0165, .02), WOOD).many([tor(o + V(0, 0, z), .019, .005, (math.pi / 2, 0, 0)) for z in (-.04, 0, .04, .12)], DLEATH, .003); q = o + V(0, 0, -.50); R = .075 if k != 'brute' else .115
            if k == 'brute': p.add(cap(o + V(0, 0, -.2), q + V(0, 0, -.12), .04, .10), WOOD, .03).many([cone(q + V(math.cos(a) * .08, math.sin(a) * .08, z), q + V(math.cos(a) * .165, math.sin(a) * .165, z - .02), .02, .002) for i, z in enumerate((.06, -.04, -.12)) for a in np.arange(i * .5, 6.2 + i * .5, 1.257)], DSTEEL, .004).add(tor(q + V(0, 0, .10), .075, .014, (math.pi / 2, 0, 0)), DSTEEL)
            else: p.add(ell(q, (R * .7,) * 3), GOLD if u['hero'] else DSTEEL).many([box(q + V(math.cos(a), math.sin(a), 0) * R * .75, (.032, .008, .06), .006, (0, 0, a)) for a in np.arange(0, 6.2, math.pi / 4)], STEEL if u['hero'] else DSTEEL, .006).add(cone(q + V(0, 0, -.05), q + V(0, 0, -.13), .022, .002), GOLD if u['hero'] else STEEL, .008)
        elif wn == 'scythe':
            p.many(spline([o + V(0, -.80, .02), o + V(0, -.2, 0), o + V(0, .4, -.02), o + V(0, .92, .03)], [.015, .018, .018, .02]), ('2a2126', 0, .8, 0), .01).many([tor(o + V(0, y_, 0), .022, .006) for y_ in (-.1, 0, .1, .7)], BONE, .003)
            bl = both(cut(ell(o + V(0, .50, -.30), (.016, .50, .56)), ell(o + V(0, .36, -.24), (.2, .50, .56))), box(o + V(0, .90, -.45), (.1, .45, .50), 0))
            p.add(bl, ('aab6c8', .8, .25, .12), .004)
        elif wn == 'staff':
            top = o + V(0, .78, -.02); p.many(spline([o + V(0, -.74, .01), o + V(.008, -.2, 0), o + V(-.006, .3, -.01), top - V(0, .12, 0)], [.013, .017, .018, .02]), WOOD, .01)
            if k == 'skeleton' or k == 'lich' or cls in ('necromancer', 'shaman'): p.add(ell(top + V(0, .0, 0), (.055, .062, .066)), BONE).add(ell(top + V(0, -.05, -.03), (.034, .03, .034)), BONE, .02).sub(mir_at(ell(top + V(.022, .005, -.055), (.016, .017, .02)), top[0]), BLACK, .005).add(mir_at(ell(top + V(.022, .005, -.047), (.008,) * 3), top[0]), G(el, 1)).many([mir_at(q, top[0]) for q in spline([top + V(.04, .03, 0), top + V(.095, .06, 0), top + V(.10, .13, 0)], [.018, .013, .002])], BONE, .008)
            else: p.add(ell(top, (.058,) * 3), G(el, 1)).many([cap(top - V(0, .13, 0) + V(math.cos(a), 0, math.sin(a)) * .018, top - V(0, .03, 0) + V(math.cos(a), 0, math.sin(a)) * .078, .013, .011) for a in (0, 2.09, 4.19)] + [cap(top - V(0, .03, 0) + V(math.cos(a), 0, math.sin(a)) * .078, top + V(0, .075, 0) + V(math.cos(a), 0, math.sin(a)) * .045, .011, .003) for a in (0, 2.09, 4.19)], GOLD, .008).add(tor(top - V(0, .14, 0), .026, .010), GOLD, .004)
        elif wn == 'bow':
            pts = [(0, -.56, .13), (0, -.50, .05), (0, -.30, -.06), (0, -.10, -.045), (0, .10, -.045), (0, .30, -.06), (0, .50, .05), (0, .56, .13)]; pts = [o + V(*q) for q in pts]
            p.many(spline([pts[0], pts[1], pts[2], pts[3]], [.006, .011, .0155, .017]) + spline([pts[4], pts[5], pts[6], pts[7]], [.017, .0155, .011, .006]), WOOD, .008).add(cap(pts[3], pts[4], .021), LEATH, .004).many([tor(o + V(0, y, -.05), .02, .006, (0, 0, 0)) for y in (-.12, .12)], GOLD, .002).add(cap(pts[0], pts[7], .0045), WHITE)
        elif wn == 'tome':
            q = o + V(0, -.0, -.09); p.add(box(q, (.10, .022, .13), .006), C('4a1f4d', .6)).add(box(q + V(.006, 0, 0), (.095, .015, .122), .003), C('e8dcc0')).many([box(q + V(sx_, .02, sz), (.018, .006, .018), .003) for sx_ in (-.085, .085) for sz in (-.112, .112)], GOLD).add(ell(q + V(0, .026, 0), (.03, .010, .03)), G(el, .8)).many([ell(q + V(.035 * math.sin(a), .16 + .02 * a, .035 * math.cos(a)), (.014, .02, .014)) for a in (0, 2.1, 4.2)], G(el, 1))
        elif wn == 'dagger':
            for n, o2 in (('weapon', H), ('weapon_l', H * V(-1, 1, 1))) if u['hero'] or k == 'hood' else (('weapon', H),):
                p2 = p if n == 'weapon' else Part('fore_l', o2, .0085); blade(p2, V(*o2), .30, .026, STEEL if u['elem'] != 'poison' else ('8fbf6a', .7, .3, .1), .009); p2.add(cap(o2 + V(0, 0, .065), o2 + V(0, 0, -.04), .014), DLEATH).add(cap(o2 + V(0, -.05, -.05), o2 + V(0, .05, -.05), .0115), GOLD if u['hero'] else DSTEEL, .005).add(ell(o2 + V(0, 0, .075), (.018,) * 3), GOLD if u['hero'] else DSTEEL, .003); parts[n] = p2
        parts['weapon'] = p
    if cls in ('fighter', 'skeleton') or wn == 'shield':
        hx = -(sx + .03); q = V(hx - .07, .93, -.02); s = Part('fore_l', (-(sx + .025), ELY, 0), .0105); r = V(.028, .23, .19) if cls != 'warden' else V(.03, .30, .21); f = (0, 0, 0)
        disc = both(ell(q + V(.05, 0, 0), (.09, r[1], r[2])), box(q + V(-.05, 0, 0), (.055, .4, .4), 0))
        s.add(disc, C(c, .5) if cls != 'skeleton' else WOOD).add(both(shell(disc, .011), cut(box(q, (.2, .5, .5), 0), ell(q, (.3, r[1] * .87, r[2] * .87)))), STEEL if cls != 'skeleton' else ('6a5340', .7, .6, 0), .003).add(ell(q + V(-.045, 0, 0), (.032, .055, .055)), GOLD if cls != 'skeleton' else DSTEEL, .006)
        if cls != 'skeleton': s.add(both(shell(disc, .008), box(q, (.2, .5, .018), 0)), GOLD, .003).add(both(shell(disc, .008), box(q, (.2, .018, .5), 0)), GOLD, .003)
        else: s.many([both(shell(disc, .005), box(q + V(0, 0, z), (.2, .5, .004), 0)) for z in (-.08, .0, .08)], DLEATH, .002)
        s.many([ell(q + V(-.022, math.cos(a) * r[1] * .92, math.sin(a) * r[2] * .92), (.014, .011, .011)) for a in np.arange(0, 6.2, .785)], GOLD if cls != 'skeleton' else DSTEEL, .002); parts['shield'] = s
def mir_at(sh, x0):
    f, lo, hi = sh; m = max(abs(lo[0] - x0), abs(hi[0] - x0))
    return (lambda p: f(np.concatenate([np.abs(p[..., :1] - x0) + x0, p[..., 1:]], -1))), V(x0 - m, lo[1], lo[2]), V(x0 + m, hi[1], hi[2])

# ---------- 野獸 ----------
def quad(u):
    c = u['color']; F, D, L = C(c, 1), C(dk(c, .45), 1), C(lt(c, .35), 1); hot = u['id'] == 'hound'; eye = G('8fd0ff' if u['id'] == 'packwolf' else 'ffcc33', 1); P = {}
    t = Part('', (0, .60, 0)); t.add(ell((0, .62, -.22), (.185, .22, .25)), F).add(ell((0, .60, .10), (.135, .155, .25)), F, .08).add(ell((0, .62, .33), (.14, .165, .17)), F, .07).add(cap((0, .68, -.30), (0, .77, -.47), .165, .135), F, .06).add(ell((0, .50, -.30), (.11, .13, .14)), L, .04)
    r = np.random.default_rng(3)
    for i in range(34): a = r.uniform(-1.5, 1.5); z = r.uniform(-.5, .05); b = V(math.sin(a) * .13, .68 + math.cos(a) * .12 - z * .12, z); t.add(cap(b, b + V(math.sin(a) * .035, .02 * math.cos(a), .09), .04, .008), C(dk(c, .2), 1) if abs(a) < .9 else F, .035)
    for i in range(9): z = -.05 + i * .06; t.add(cap((0, .76 - abs(i - 4) * .004, z), (0, .80, z + .09), .035, .005), D, .025)
    if hot: t.many([cone((0, .80, -.42 + i * .085), (0, .97 - .008 * i, -.34 + i * .10), .042, .003) for i in range(9)], G('ff6a1f', .9), .012).many([mir(cap((.15, .66 - .02 * i, -.32 + .15 * i), (.165, .54, -.28 + .15 * i), .010)) for i in range(4)], G('ff7a2a', .8), .004)
    P['torso'] = t; hp = V(0, .79, -.53); h = Part('torso', hp, .0095)
    h.add(ell(hp + V(0, .02, -.03), (.105, .10, .125)), F).add(cap(hp + V(0, -.01, -.10), hp + V(0, -.035, -.25), .06, .042), F, .04).add(cap(hp + V(0, -.05, -.08), hp + V(0, -.075, -.22), .042, .026), L, .02).sub(cap(hp + V(-.04, -.058, -.24), hp + V(.04, -.058, -.24), .006), BLACK, .008).sub(mir(cap(hp + V(.045, -.058, -.23), hp + V(.05, -.05, -.10), .006)), BLACK, .008)
    h.add(ell(hp + V(0, -.012, -.285), (.024, .019, .02)), BLACK, .005).add(mir(cone(hp + V(.022, -.055, -.255), hp + V(.024, -.09, -.262), .008, .001)), BONE).many([mir(cone(hp + V(.036, -.056, -.22 + i * .03), hp + V(.037, -.075, -.22 + i * .03), .006, .001)) for i in range(4)], BONE)
    h.add(mir(cone(hp + V(.06, .07, .02), hp + V(.09, .20, .03), .042, .004, .003, .6)), D, .015).sub(mir(cone(hp + V(.062, .09, -.012), hp + V(.086, .175, .006), .022, .002)), C('b98a80'), .004).add(mir(cap(hp + V(.025, .055, -.115), hp + V(.075, .072, -.07), .017)), D, .012).add(mir(ell(hp + V(.045, .03, -.118), (.017, .012, .012))), eye).many([mir(cap(hp + V(.09, -.02 + i * .03, .02), hp + V(.135, -.045 + i * .03, .10), .03, .004)) for i in range(3)], F, .02); P['head'] = h
    for n, x, z, back in (('leg_a', -.10, -.26, 0), ('leg_b', .10, -.26, 0), ('leg_c', -.10, .36, 1), ('leg_d', .10, .36, 1)):
        g = Part('', (x, .56, z)); pts = [(x, .56, z), (x, .30, z + (.05 if not back else -.05)), (x, .16, z + (0 if not back else .07)), (x, .05, z)]
        g.many(spline(pts, [.105, .056, .040, .042]), F, .03).add(ell((x, .035, z - .03), (.045, .035, .06)), D, .015).many([cone((x + i * .022, .03, z - .075), (x + i * .024, .012, z - .115), .010, .001) for i in (-1, 0, 1)], BLACK, .002).sub(box((x, -.05, z), (.2, .05, .3), 0), None, 0); P[n] = g
    ta = Part('torso', (0, .68, .46)); ta.many(spline([(0, .68, .44), (0, .66, .58), (0, .56, .72), (0, .48, .82)], [.05, .072, .06, .008]), D, .03).many([cap((.03 * (-1) ** i, .66 - i * .03, .56 + i * .045), (.06 * (-1) ** i, .60 - i * .035, .66 + i * .045), .03, .004) for i in range(5)], F, .02); P['tail'] = ta
    return P

def spider(u):
    c = u['color']; S, D = (c, .15, .35, 0), (dk(c, .4), .15, .4, 0); R = ('c0392b', 0, .4, .15); P = {}; r = np.random.default_rng(2)
    t = Part('', (0, .48, 0), .014); t.add(ell((0, .50, -.12), (.17, .12, .19)), S).add(ell((0, .62, .40), (.30, .26, .36)), S, .05).add(cone((0, .52, .70), (0, .48, .82), .06, .01), D, .03)
    t.many([mir(ell((.10 + .02 * i, .86 - .05 * abs(i - 1), .22 + i * .16), (.055 - .01 * i, .02, .05))) for i in range(3)], R, .006).add(both(shell(ell((0, .62, .40), (.30, .26, .36)), .006), box((0, .9, .4), (.018, .2, .3), 0)), R, .004)
    for i in range(46): a = r.uniform(-1.5, 1.5); z = r.uniform(.12, .68); b = V(.27 * math.sin(a), .62 + .24 * math.cos(a), z); t.add(cap(b, b + V(math.sin(a) * .06, math.cos(a) * .06, .05), .008, .002), D)
    P['torso'] = t; h = Part('torso', (0, .50, -.30), .009); h.add(ell((0, .52, -.34), (.11, .095, .10)), S).many([mir(ell(q, (s,) * 3)) for q, s in (((.034, .575, -.415), .024), ((.075, .57, -.385), .017), ((.03, .53, -.435), .015), ((.07, .53, -.415), .012))], G('ff3a3a', 1)).add(mir(cap((.04, .47, -.40), (.045, .42, -.44), .036, .024)), D, .015).add(mir(cone((.045, .42, -.445), (.025, .32, -.43), .018, .002)), BLACK, .004); P['head'] = h
    for i in range(8):
        s = -1 if i % 2 == 0 else 1; a = -.95 + (i // 2) * .62; d = V(math.cos(a) * s, 0, math.sin(a)); o = V(.13 * s, .52, -.12 + (i // 2 - 1.5) * .05); g = Part('', o); k1 = o + d * .30 + V(0, .30, 0); k2 = o + d * .62 + V(0, .02, 0); k3 = o + d * .76 + V(0, -.51, 0)
        g.many(spline([o, k1, k2, k3], [.036, .030, .022, .005]), S, .008).add(ell(k1, (.036,) * 3), D, .01).add(ell(k2, (.027,) * 3), D, .01).add(tor(o + d * .15 + V(0, .15, 0), .036, .008), R, .003); P['leg_' + 'abcdefgh'[i]] = g
    return P

def lizard(u, drake=False):
    c = u['color']; S, D = C(c, .45), C(dk(c, .4), .5); hot = G('ff7a1f', .45) if not drake else C(lt(c, .55), .4); sp = G('ffb04a', .5) if not drake else ('dfeef5', .1, .3, .1); P = {}; up = .22 if drake else 0; Y = (.40 if drake else .31) + up
    t = Part('', (0, Y, 0), .0135); t.add(ell((0, Y + .02, -.12), (.19, .165, .27)), S).add(ell((0, Y, .18), (.16, .14, .27)), S, .08).add(ell((0, Y - .05, -.05), (.14, .12, .36)), hot, .03)
    hp = V(0, Y + .10, -.52) if not drake else V(0, Y + .48, -.62)
    if drake: t.many(spline([(0, Y + .06, -.28), (0, Y + .24, -.46), (0, Y + .40, -.50), hp], [.14, .105, .085, .08]), S, .05)
    else: t.add(cap((0, Y + .05, -.3), hp, .13, .10), S, .05)
    back = [(0, Y + .17 - .01 * i, -.30 + i * .11, .13 - .012 * abs(i - 2)) for i in range(7)] + ([(0, Y + .30, -.40, .08), (0, Y + .42, -.42, .07)] if drake else [])
    t.many([cone((0, y - .03, z), (0, y + s, z + s * .6), .038, .002, 0, 1.4) for _, y, z, s in back], sp, .012); r = np.random.default_rng(5)
    for i in range(60): a = r.uniform(-1.6, 1.6); z = r.uniform(-.35, .4); R = .178 if z < .1 else .15; t.add(ell((R * math.sin(a), Y + .02 + R * .88 * math.cos(a), z), (.026, .026, .034)), C(dk(c, .18), .5), .012)
    P['torso'] = t; h = Part('torso', hp, .009)
    h.add(ell(hp + V(0, .02, -.04), (.105, .085, .13)), S).add(cap(hp + V(0, .0, -.12), hp + V(0, -.02, -.30), .068, .045), S, .04).add(cap(hp + V(0, -.06, -.06), hp + V(0, -.085, -.26), .05, .032), hot if not drake else S, .012).sub(cap(hp + V(-.09, -.048, -.33), hp + V(.09, -.048, -.33), .008), BLACK, .008).sub(mir(cap(hp + V(.07, -.05, -.28), hp + V(.08, -.042, -.08), .008)), BLACK, .008)
    h.many([mir(cone(hp + V(.052 - .003 * i, -.045, -.30 + i * .04), hp + V(.054 - .003 * i, -.078, -.302 + i * .04), .009, .001)) for i in range(6)], BONE, .002).add(mir(cap(hp + V(.03, .075, -.12), hp + V(.085, .082, -.03), .024)), D, .015).add(mir(ell(hp + V(.072, .042, -.10), (.018, .017, .022))), G('ffd23a' if not drake else '8fe6ff', 1)).sub(mir(ell(hp + V(.02, .015, -.335), (.01, .009, .012))), BLACK, .005)
    if drake: horn(h, [hp + V(.055, .08, .02), hp + V(.10, .14, .12), hp + V(.12, .16, .24), hp + V(.10, .22, .34)], [.032, .026, .017, .003], ('cfd9de', .1, .35, 0)); h.many([mir(cone(hp + V(.08, -.02 - .03 * i, .0 + .02 * i), hp + V(.16, -.03 - .05 * i, .11), .02, .002)) for i in range(3)], sp, .008)
    else: h.many([mir(cone(hp + V(.06 + .015 * i, .05 - .04 * i, .03), hp + V(.13 + .02 * i, .10 - .07 * i, .15), .024, .002)) for i in range(3)], sp, .008)
    P['head'] = h
    for n, s, z, bk in (('leg_a', -1, -.26, 0), ('leg_b', 1, -.26, 0), ('leg_c', -1, .24, 1), ('leg_d', 1, .24, 1)):
        o = V(.13 * s, Y, z); q = o + V(.21 * s, .02 if not drake else -.10, .05 if not bk else -.04); f = V(.31 * s if not drake else .22 * s, .05, z - .02); g = Part('', o); g.many(spline([o, q, f], [.082, .055, .038]), S, .02).add(ell(f + V(0, -.02, -.03), (.05, .03, .07)), S, .015).many([cone(f + V(i * .025, -.02, -.08), f + V(i * .034, -.043, -.14), .014, .001) for i in (-1, 0, 1)], BLACK, .004).add(ell(q, (.05, .06, .05)), D, .02); P[n] = g
    ta = Part('torso', (0, Y, .36)); L = 1.25 if drake else 1.0; pts = [(0, Y, .32), (.03, Y - .06, .32 + .24 * L), (-.04, Y - .14, .32 + .5 * L), (.03, max(.06, Y - .24), .32 + .76 * L), (.12, max(.05, Y - .26), .32 + .98 * L)]; ta.many(spline(pts, [.125, .092, .062, .036, .008]), S, .03).many([cone(V(*pts[i]) * (1 - q) + V(*pts[i + 1]) * q + V(0, .05, 0), V(*pts[i]) * (1 - q) + V(*pts[i + 1]) * q + V(0, .16 - .025 * i, .06), .026, .002) for i in range(4) for q in (.2, .7)], sp, .008); P['tail'] = ta
    if drake: wings(P, 'torso', (.12, Y + .16, -.14), .95, C(lt(c, .12)), C(dk(c, .35)))
    return P

def ghost(u):
    c = u['color']; W, D = (c, 0, .6, .22), (dk(c, .25), 0, .6, .12); P = {}; t = Part('', (0, .55, 0)); y = 1.36
    t.add(cone((0, 1.22, 0), (0, .18, .10), .14, .27, .02, .8, 9, .05), W).add(ell((0, 1.10, 0), (.20, .19, .14)), W, .06).add(mir(cap((.05, 1.24, 0), (.19, 1.20, 0), .07)), W, .05)
    r = np.random.default_rng(8)
    for i in range(11): a = i * .571; b = V(.23 * math.sin(a), .26, .09 + .18 * math.cos(a)); t.add(cap(b, b * V(1.15, 0, 1.15) + V(0, .02 + .12 * r.random(), .06), .045, .003), W, .03)
    P['torso'] = t; h = Part('torso', (0, 1.27, 0), .01); o = ell((0, y + .02, .02), (.145, .175, .155)); h.add(cut(cut(o, ell((0, y - .01, -.02), (.118, .15, .14))), ell((0, y - .02, -.15), (.09, .125, .09))), W).add(cap((0, y + .12, .09), (0, y + .08, .23), .07, .01), W, .05).add(ell((0, y - .01, .01), (.085, .11, .08)), BLACK).add(mir(ell((.036, y + .015, -.068), (.022, .016, .014), (0, 0, .3))), G('e8ffff', 1)).add(cone((0, y - .10, .02), (0, 1.12, .02), .12, .19, .02, .85, 8, .012), W, .04); P['head'] = h
    a = Part('torso', (.20, 1.20, 0)); a.add(cone((.19, 1.23, 0), (.26, .84, -.05), .06, .10, .02, 1, 6, .014), W); f = Part('arm_r', (.24, .98, -.03)); H = V(.26, .84, -.06)
    f.many([q for i in range(4) for q in spline([H + V((i - 1.5) * .022, .03, 0), H + V((i - 1.5) * .034, -.07, -.03), H + V((i - 1.5) * .036, -.15, -.015)], [.014, .011, .002])], D, .008); P['arm_r'], P['fore_r'] = a, f; mirror(P, 'arm'); mirror(P, 'fore'); return P

def slime(u):  # 一團半透明的泥：表面冒泡，裡面泡著骨頭和長劍
    c = u['color']; r = np.random.default_rng(9); t = Part('', (0, 0, 0), .014); S = (c, .05, .12, .10); D = (dk(c, .35), .05, .15, .05)
    t.add(cut(ell((0, .30, 0), (.46, .42, .44)), box((0, -.3, 0), (1, .3, 1), 0)), S).add(cut(ell((0, .05, .02), (.60, .13, .58)), box((0, -.3, 0), (1, .3, 1), 0)), S, .12)
    for i in range(9): q = r.uniform(0, 6.28); R = r.uniform(.42, .58); t.add(ell((math.sin(q) * R, .05, math.cos(q) * R), (.10, .045, .10)), S, .06)
    for i in range(13): q = r.uniform(0, 6.28); z = r.uniform(.2, 1.25); b = V(.45 * math.sin(q) * math.cos(z), .30 + .41 * math.sin(z), .43 * math.cos(q) * math.cos(z)); t.add(ell(b, (float(r.uniform(.03, .07)),) * 3), S if i % 3 else D, .02)
    t.sub(mir(ell((.15, .42, -.375), (.075, .085, .07))), D, .03).add(mir(ell((.15, .42, -.345), (.045, .055, .035))), G('f4ffb0', 1)).sub(cap((-.12, .24, -.45), (.12, .24, -.45), .035), D, .03)
    t.add(cap((.20, .50, .10), (.34, .80, .16), .022), BONE, .01).add(ell((.345, .82, .165), (.04, .03, .03)), BONE, .01).add(box((-.22, .72, .05), (.03, .20, .008), .004, (.15, 0, .35)), STEEL, .004).add(box((-.285, .90, .08), (.075, .012, .016), .005, (.15, 0, .35)), GOLD, .004).add(cap((-.29, .91, .08), (-.325, 1.0, .10), .014), LEATH, .004)
    return {'torso': t}

def barrel(u):
    c = u['color']; W, I = C(c, .75), ('4a4f57', .8, .45, 0); t = Part('', (0, 0, 0), .014); prof = lambda y: .30 + .055 * math.cos((y - .47) * 3.0)
    def body(p):
        r = np.sqrt(p[..., 0] ** 2 + p[..., 2] ** 2); a = np.arctan2(p[..., 0], p[..., 2]); R = .30 + .055 * np.cos((p[..., 1] - .47) * 3.0) - .009 * np.exp(-(np.abs(((a * 14 / (2 * np.pi)) % 1) - .5) / .06) ** 2); return np.maximum(r - R, np.abs(p[..., 1] - .47) - .46) * .8
    t.add((body, V(-.38, 0, -.38), V(.38, .95, .38)), W).sub(cone((0, .90, 0), (0, 1.0, 0), .265, .27), C(dk(c, .3)), .004).many([tor((0, y, 0), prof(y) + .002, .014, None, 1, 2.2) for y in (.10, .28, .66, .84)], I, .003).many([ell((math.sin(a) * (prof(y) + .012), y, math.cos(a) * (prof(y) + .012)), (.014,) * 3) for y in (.10, .84) for a in np.arange(0, 6.2, .785)], I)
    for a in (0, 2.094, 4.189): o = V(math.sin(a) * .355, .47, math.cos(a) * .355); t.add(both(shell((body, V(-.38, 0, -.38), V(.38, .95, .38)), .006), both(cone(o * V(.5, 1, .5), o * V(1.3, 1, 1.3), .085, .085), cone(o * V(.5, 1, .5), o * V(1.3, 1, 1.3), .085, .085))), G('ff6a1f', .5), .002)
    t.many(spline([(0, .90, 0), (.03, .98, .01), (.0, 1.05, .03), (.04, 1.11, .02)], [.014, .012, .011, .010]), C('d8c9a0'), .004).add(ell((.045, 1.13, .02), (.02, .026, .02)), G('ffb347', 1)); return {'torso': t}

# ---------- 場景物件：灰階，顏色由遊戲依場地主題上色 ----------
ST, S2, S3 = ('b8b8b8', 0, .9, 0), ('8e8e8e', 0, .95, 0), ('d6d6d6', 0, .85, 0)
def chips(p, r, lo, hi, n, s):
    for _ in range(n): p.sub(ell(r.uniform(lo, hi), r.uniform(s * .6, s * 1.4, 3), tuple(r.uniform(-1, 1, 3))), S2, .02)
def shard(a, b, R, sides=6, turn=0.0):
    """有稜有角的晶柱：前七成等粗，之後收成尖"""
    a, b = V(*a), V(*b); ab = b - a; H = float(np.sqrt(ab @ ab)); ax = ab / H
    u = np.cross(ax, V(0, 0, 1) if abs(ax[2]) < .9 else V(1, 0, 0)); u /= np.sqrt(u @ u); w = np.cross(ax, u)
    def f(p):
        q = p - a; h = q @ ax; x, y = q @ u, q @ w; d = np.max([x * math.cos(turn + k * math.tau / sides) + y * math.sin(turn + k * math.tau / sides) for k in range(sides)], 0)
        t = np.clip(h / H, 0, 1); return np.maximum(d - R * np.minimum(.78 + t * .32, (1 - t) / .3), -h) * .8
    return f, np.minimum(a, b) - R * 1.2, np.maximum(a, b) + R * 1.2
def prop(name):
    r = np.random.default_rng(sum(map(ord, name))); p = Part('', (0, 0, 0), .03); K = name.rstrip('0123456789')
    if K == 'pillar':
        p.add(box((0, .12, 0), (.6, .13, .6), .03), ST).add(box((0, .32, 0), (.52, .08, .52), .03), S3).add(tor((0, .44, 0), .44, .075), ST)
        def shaft(q):
            a = np.arctan2(q[..., 0], q[..., 2]); R = .455 - .018 * q[..., 1] - .026 * np.abs(np.cos(a * 8)) ** .6; return np.maximum(np.sqrt(q[..., 0] ** 2 + q[..., 2] ** 2) - R, np.abs(q[..., 1] - 1.68) - 1.24) * .8
        p.add((shaft, V(-.5, .4, -.5), V(.5, 3, .5)), ST, .02).add(tor((0, 2.88, 0), .40, .06), S3, .02).add(cone((0, 2.9, 0), (0, 3.14, 0), .40, .56, .03), ST, .02).add(box((0, 3.27, 0), (.6, .13, .6), .03), S3)
        chips(p, r, (-.62, .1, -.62), (.62, 3.4, .62), 14, .07); p.many([cap((.46 * math.sin(a), y, .46 * math.cos(a)), (.44 * math.sin(a + .3), y + .5, .44 * math.cos(a + .3)), .012) for a, y in ((1, 1), (3.4, 1.9))], ('4a4a4a', 0, 1, 0), 0)
    elif K == 'wall':  # 3 x 1.1 x 0.6 的石塊牆
        y = 0.0
        for row, h in enumerate((.36, .33, .29)):
            x = -1.5
            while x < 1.49:
                w = min(1.5 - x, r.uniform(.42, .78)); w = 1.5 - x if 1.5 - x - w < .25 else w
                p.add(box((x + w / 2, y + h / 2, r.uniform(-.012, .012)), (w / 2 - .012, h / 2 - .010, .285), .045, (0, r.uniform(-.02, .02), 0)), (ST, S2, S3)[r.integers(3)]); x += w
            y += h
        p.add(box((0, .48, 0), (1.47, .47, .24), .01), ('4a4a4a', 0, 1, 0))
        for i in range(3): p.add(box((-1 + i, 1.045, 0), (.50, .062, .33), .03, (0, r.uniform(-.015, .015), 0)), S3)
        chips(p, r, (-1.5, .12, .30), (1.5, .98, .34), 5, .06); chips(p, r, (-1.5, .12, -.34), (1.5, .98, -.30), 5, .06); chips(p, r, (-1.55, 1.08, .30), (1.55, 1.12, .36), 6, .06)
    elif K == 'rock':
        for i in range(5): c = r.uniform((-.3, 0, -.3), (.3, .16, .3)); p.add(both(ell(c, r.uniform(.14, .34, 3)), box(c, r.uniform(.12, .24, 3), .02, tuple(r.uniform(-1, 1, 3)))), (ST, S2)[i % 2], .02)
    elif K == 'brazier':
        I, R_ = ('3c3a40', .8, .5, 0), ('6a5346', .7, .6, 0)
        for a in (0, 2.094, 4.189): p.many(spline([(math.sin(a) * .36, 0, math.cos(a) * .36), (math.sin(a) * .13, .7, math.cos(a) * .13), (math.sin(a) * .10, 1.3, math.cos(a) * .10), (math.sin(a) * .30, 1.86, math.cos(a) * .30)], [.04, .03, .03, .035]), I, .02)
        p.add(cut(both(ell((0, 2.12, 0), (.40, .34, .40)), box((0, 1.9, 0), (.5, .26, .5), 0)), ell((0, 2.22, 0), (.34, .30, .34))), I).add(tor((0, 2.15, 0), .385, .03), R_).many([cone((math.sin(a) * .39, 2.14, math.cos(a) * .39), (math.sin(a) * .47, 2.34, math.cos(a) * .47), .028, .003) for a in np.arange(0, 6.2, .785)], R_, .01).add(tor((0, .75, 0), .15, .022), R_).many([ell(r.uniform((-.2, 2.0, -.2), (.2, 2.08, .2)), (.09, .07, .09)) for _ in range(9)], G('ff6a1f', .7))
    elif K == 'crowd':  # 觀眾：衣服留灰階，皮膚用發光值當記號，由場景著色
        i = int(name[5:]); T, S_, H = ('dcdcdc', 0, 1, 0), ('dcae8a', 0, 1, 1), (('2a1c16', '5a3a22', 'b9b2a6', '7a2f1c')[i % 4], 0, 1, 1); p.cell = .03; D = ('6e6a66', 0, 1, 0)
        p.add(cone((0, 0, 0), (0, .62, 0), .25, .17, .04, .8), T).add(ell((0, .60, 0), (.24, .16, .16)), T, .06).add(ell((0, .93, 0), (.125, .15, .135)), S_).add(cap((0, .7, 0), (0, .85, 0), .06), S_, .02)
        if i % 3 == 2: p.add(cut(ell((0, .94, .02), (.165, .19, .175)), ell((0, .92, -.13), (.11, .14, .10))), T)
        else: p.add(ell((0, .98, .035), (.14, .13, .14)), H)
        A = [((.40, .95, -.08), (.36, 1.25, -.1)), ((.36, .42, -.10), (.16, .46, -.26)), ((.42, .74, -.2), (.22, .98, -.26)), ((.34, .40, 0), (.20, .22, -.2))][i % 4]
        p.many([mir(cap((.21, .64, 0), A[0], .068, .058))], T, .04).add(mir(cap(A[0], A[1], .05, .045)), S_, .02)
        p.add(ell((0, .645, 0), (.27, .085, .15)), T, .07).add(tor((0, .36, 0), .195, .032, sz=.8), D, .01).add(tor((0, .755, 0), .085, .03), D, .01)  # 肩膀、腰帶、領口
        p.many([mir(ell((.09, .03, -.16), (.055, .045, .10)))], D, .01).many([mir(ell(A[1], (.058, .062, .058)))], S_, .02).many([mir(ell(((A[0][0] * .75 + A[1][0] * .25), (A[0][1] * .75 + A[1][1] * .25), (A[0][2] * .75 + A[1][2] * .25)), (.075, .075, .075)))], T, .03)  # 鞋、手掌、袖口
        p.add(ell((0, .925, -.14), (.026, .032, .034)), S_, .015).many([mir(ell((.05, .962, -.122), (.024, .02, .02)))], ('1c1412', 0, 1, 1), 0).add(ell((0, .868, -.122), (.04, .012, .02)), ('5a2420', 0, 1, 1), 0)  # 鼻子、眼睛、嘴
        if i in (1, 3): p.add(ell((0, .825, -.085), (.085, .075, .065)), H, .01)
        if i in (0, 5): p.add(cap((-.2, .66, -.12), (.17, .37, -.17), .035), D, .01)  # 斜背帶
        if i == 4: p.add(cap((.36, 1.2, -.1), (.36, 1.95, -.1), .02), H).add(box((.36, 1.72, .16), (.02, .18, .26), .01), T)
    elif K == 'tree':  # 針葉樹：一層層下垂、邊緣不齊的枝葉
        p.cell = .075; p.add(cap((0, 0, 0), (0, 4.6, 0), .19, .04), ('6a4a34', 0, 1, 0))
        for k in range(7): y = 1.1 + k * .62; R = 1.55 - k * .20; p.add(cone((r.uniform(-.06, .06), y + .95, r.uniform(-.06, .06)), (0, y - .1, 0), .03, R, .03, 1, int(r.integers(7, 11)), .20 * R), ('c8c8c8' if k % 2 else 'a4a4a4', 0, 1, 0), .05)
    elif K in ('ice', 'obsid'):  # 一叢往外斜的晶柱
        M1, M2 = (('cfe6f4', .1, .16, 0), ('9cc4de', .1, .12, 0)) if K == 'ice' else (('2a2226', .25, .28, 0), ('1b1518', .3, .22, 0))
        for i in range(6): a = i * 1.05 + r.uniform(0, .5); H = 1.75 if i == 0 else r.uniform(.6, 1.25); t = 0 if i == 0 else r.uniform(.22, .42); q = V(math.sin(a), 0, math.cos(a)); p.add(shard(q * (.0 if i == 0 else .22), q * (.22 + t * H) * (i > 0) + V(.08, H, 0), .20 if i == 0 else r.uniform(.10, .16), 6 if K == 'ice' else 5, a), (M1, M2)[i % 2])
        if K == 'obsid': p.many([ell((math.sin(a) * .26, .03, math.cos(a) * .26), (.16, .05, .13)) for a in np.arange(0, 6.2, 1.05)], G('ff5a14', .8))
    elif K == 'fern':  # 一叢闊葉
        p.cell = .022
        for i in range(11 if name[-1] == '1' else 8):
            q = i * 2.4 + r.uniform(0, .4); L = r.uniform(.55, .95); d_ = V(math.sin(q), 0, math.cos(q)); m = ('7fa050' if i % 2 else '5c8038', 0, .85, 0)
            p.many([both(cap(d_ * L * a0 + V(0, .85 * math.sin(a0 * 2.4) * L, 0), d_ * L * a1 + V(0, .85 * math.sin(a1 * 2.4) * L, 0), .13 * (1.15 - a0), .13 * (1.1 - a1)), ell(d_ * L * (a0 + a1) / 2 + V(0, .85 * math.sin((a0 + a1) * 1.2) * L, 0), (.30, .075, .30))) for a0, a1 in ((0, .25), (.25, .5), (.5, .75), (.75, 1))], m, .02)
        p.add(ell((0, .05, 0), (.16, .10, .16)), ('4a5a30', 0, 1, 0), .04)
    elif K == 'spire':  # 被雷劈過的岩柱，裂縫發藍光
        for i in range(5): q = i * 1.3 + r.uniform(0, .5); H = 1.9 if i == 0 else r.uniform(.5, 1.2); t_ = 0 if i == 0 else .28; u_ = V(math.sin(q), 0, math.cos(q)); p.add(shard(u_ * (.0 if i == 0 else .24), u_ * (.24 + t_ * H) * (i > 0) + V(.05, H, 0), .24 if i == 0 else r.uniform(.12, .2), 5, q), (ST, S2)[i % 2])
        p.many(spline([(.02, .15, -.23), (-.05, .6, -.20), (.06, .95, -.17), (.0, 1.35, -.13)], [.016, .014, .012, .006]), G('8fa8ff', 1), .004)
    elif K == 'tomb':
        i = int(name[4:]); p.add(box((0, .06, 0), (.42, .08, .24), .03), S2)
        if i == 1: p.add(both(cap((0, .2, 0), (0, .78, 0), .34), box((0, .55, 0), (.4, .7, .085), .03)), ST).sub(tor((0, .8, -.09), .15, .022, (math.pi / 2, 0, 0)), S2, .005).many([], ST)
        elif i == 2: p.add(box((0, .7, 0), (.085, .66, .075), .025), ST).add(box((0, .95, 0), (.34, .085, .07), .025), ST).add(tor((0, .95, 0), .2, .04, (math.pi / 2, 0, 0)), S3)
        else: p.add(both(box((0, .5, 0), (.33, .5, .09), .03, (0, 0, .12)), (lambda q: (q[..., 1] - .8 - .25 * np.sin(q[..., 0] * 9 + 1) * .5 - q[..., 0] * .5) * .7, V(-1, -1, -1), V(1, 1.2, 1))), ST).add(box((.42, .06, -.2), (.2, .06, .13), .03, (0, .5, .1)), S2)
        chips(p, r, (-.36, .1, -.1), (.36, 1.1, -.08), 7, .04)
        if i != 2: p.many([box((0, y, -.092), (w, .014, .01), 0) for y, w in ((.52, .19), (.44, .15), (.36, .17))], ('5a5a5a', 0, 1, 0), 0)
    elif K == 'candle':  # 一堆蠟燭
        for i in range(7): x, z = r.uniform(-.26, .26, 2); h = r.uniform(.12, .42); p.add(cap((x, 0, z), (x, h, z), .05, .042), ('d8cfae', 0, .5, 0), .03).add(ell((x, h + .085, z), (.022, .05, .022)), G('9dffcf', 1))
        p.add(ell((0, .0, 0), (.36, .05, .34)), ('c4ba98', 0, .5, 0), .05); p.cell = .016
    elif K == 'lamp':  # 石燈籠
        p.add(box((0, .1, 0), (.3, .1, .3), .03), ST).add(cone((0, .15, 0), (0, .95, 0), .14, .11, .02), S2).add(box((0, 1.0, 0), (.25, .06, .25), .02), ST).add(cut(box((0, 1.24, 0), (.2, .2, .2), .02), both(box((0, 1.24, 0), (.13, .13, .4), .01), box((0, 1.24, 0), (.3, .3, .3), 0))), S3)
        p.add(box((0, 1.24, 0), (.15, .15, .15), .03), G('ffd58a', 1)).add(cone((0, 1.43, 0), (0, 1.68, 0), .40, .07, .02), S2).add(ell((0, 1.74, 0), (.07, .09, .07)), S3); p.cell = .018
    elif K == 'cactus':
        i = int(name[6:]); rib = lambda a, b, R: (lambda q, f=cap(a, b, R): f[0](q) + .02 * np.cos(np.arctan2(q[..., 0] - a[0], q[..., 2] - a[2]) * 9), cap(a, b, R)[1], cap(a, b, R)[2]); K1 = ('7d9a4e', 0, .8, 0)
        if i == 1: p.add(rib((0, 0, 0), (0, 1.35, 0), .17), K1).many([cap((0, .55, 0), (.36, .62, 0), .085), cap((.36, .62, 0), (.38, 1.05, 0), .095), cap((0, .75, 0), (-.32, .80, .03), .08), cap((-.32, .8, .03), (-.33, 1.15, .03), .085)], K1, .05)
        else: p.many([rib((x, 0, z), (x * 1.1, h, z), R) for x, z, h, R in ((0, 0, .34, .24), (.33, .1, .18, .17), (-.22, .22, .12, .14))], K1, .03).add(ell((0, .60, 0), (.07, .05, .07)), C('d8527a'))
        p.cell = .02
    elif K == 'jar':
        W_ = ('b0643c', 0, .7, 0); p.add(cut(ell((0, .40, 0), (.27, .36, .27)), box((0, -.2, 0), (.5, .22, .5), 0)), W_).add(cone((0, .68, 0), (0, .88, 0), .10, .15, .02), W_, .05).sub(ell((0, .92, 0), (.10, .12, .10)), BLACK).many([mir(tor((.17, .72, 0), .09, .022, (math.pi / 2, 0, 0)))], W_, .02).add(tor((0, .47, 0), .262, .018, flat=2), C('e0c08a')).add(tor((0, .34, 0), .262, .012), C('4a2418')); p.cell = .016
    elif K == 'palm':
        p.cell = .06; T_ = spline([(0, 0, 0), (.18, 1.6, 0), (.55, 3.2, 0), (1.1, 4.7, 0)], [.24, .17, .14, .12]); p.many(T_, ('8a6a48', 0, 1, 0))
        for i in range(9): a = i * .698 + .2; L = r.uniform(1.6, 2.1); d = V(math.sin(a), 0, math.cos(a)); c = V(1.1, 4.7, 0); p.many([both(cap(c + d * L * u0 + V(0, .55 * math.sin(u0 * 2.6) - u0 * u0 * 1.1, 0), c + d * L * u1 + V(0, .55 * math.sin(u1 * 2.6) - u1 * u1 * 1.1, 0), .24 * (1.1 - u0), .24 * (1.05 - u1)), ell(c + d * L * (u0 + u1) / 2 + V(0, .55 * math.sin((u0 + u1) * 1.3) - ((u0 + u1) / 2) ** 2 * 1.1, 0), (.5, .16, .5))) for u0, u1 in ((0, .25), (.25, .5), (.5, .75), (.75, 1))], ('6f8c46' if i % 2 else '587238', 0, .9, 0), .03)
        p.many([ell((1.1 + .16 * math.sin(a), 4.5, .16 * math.cos(a)), (.12, .13, .12)) for a in (0, 2, 4)], ('5a3a20', 0, .8, 0), 0)
    elif K == 'dead':  # 枯樹
        p.cell = .05; B_ = ('5c5048', 0, 1, 0)
        def limb(a, d, L, R, k):
            b = a + d * L; p.add(cap(a, b, R, R * .62), B_, .04)
            if k:
                for _ in range(2 + (k > 2)): n = d + V(*r.uniform((-.85, -.15, -.85), (.85, .45, .85))); limb(b, n / np.sqrt(n @ n), L * r.uniform(.6, .8), R * .6, k - 1)
        limb(V(0, 0, 0), V(.08, 1, .03), 1.7, .26, 4)
    elif K == 'tent':  # 門口朝 -z
        p.cell = .035; W = 1.7; tri = lambda t: (lambda q: np.maximum((np.abs(q[..., 0]) * 1.45 + q[..., 1] * W * .85 - (W * 1.45 - t) - .10 * np.sin(q[..., 2] * 1.9 + .6) * q[..., 1] * (2.4 - q[..., 1])) * .55, np.maximum(-q[..., 1], np.abs(q[..., 2]) - 1.8 + t * .3)), V(-1.9, 0, -1.9), V(1.9, 2.9, 1.9))
        p.add(cut(cut(tri(0), tri(.16)), ((lambda q: np.maximum(np.maximum(np.abs(q[..., 0]) - .62 + q[..., 1] * .33, q[..., 2] + 1.2), -q[..., 1] - 1)), V(-1, 0, -2), V(1, 2, -1))), ('d0d0d0', 0, 1, 0)).add(box((0, .9, .4), (1.0, .85, .6), .1), ('2a2624', 0, 1, 0))
        p.many([mir(cap((1.75, 0, z), (-.12, 3.0, z), .035)) for z in (-1.82, 1.82)], WOOD, 0).add(cap((0, 2.78, -2.0), (0, 2.78, 2.0), .035), WOOD)
    elif K == 'skull':
        p.cell = .011; h = .13; p.add(ell((0, h + .03, .01), (.11, .115, .125)), BONE).add(ell((0, h - .05, -.045), (.07, .055, .06)), BONE, .03).sub(mir(ell((.042, h + .012, -.115), (.032, .034, .045))), BLACK, .01).sub(ell((0, h - .035, -.125), (.014, .024, .03)), BLACK, .005)
        p.many([cap((.2, .03, -.1), (.42, .035, .12), .02), cap((.16, .03, .2), (-.12, .04, .3), .018)], BONE).many([ell(q, (.03, .028, .03)) for q in ((.2, .03, -.12), (.2, .03, -.085), (.42, .035, .14), (.44, .035, .11))], BONE, .01)
    elif K == 'relic':  # 插在地上的舊兵器
        p.cell = .013; RS = ('8d8a86', .7, .55, 0); i = int(name[5:])
        if i == 1: p.add(both(box((0, .38, 0), (.055, .42, .012), .004, (0, 0, .18)), box((0, .5, 0), (.4, .5, .3), 0)), RS).add(box((-.145, .80, 0), (.16, .025, .028), .01, (0, 0, .18)), ('a07c3a', .7, .5, 0)).add(cap((-.15, .82, 0), (-.18, .99, 0), .02), LEATH).add(ell((-.185, 1.02, 0), (.034,) * 3), ('a07c3a', .7, .5, 0))
        elif i == 2: p.add(cap((0, 0, 0), (.42, 1.65, .1), .022), WOOD).add(cone((.42, 1.63, .1), (.50, 1.95, .12), .05, .003), RS).add(both(box((.47, 1.45, .1), (.02, .16, .2), .006, (0, 0, -.25)), box((.4, 1.4, .2), (.3, .3, .14), 0)), C('9b2f26'))
        else: d = both(ell((0, .1, .05), (.36, .36, .10)), box((0, .3, 0), (.5, .3, .5), 0)); p.add((lambda q: d[0](q @ rotm((.45, 0, 0))), V(-.45, 0, -.35), V(.45, .6, .35)), C('7a3026')).add((lambda q: tor((0, .1, .0), .33, .03, (math.pi / 2, 0, 0))[0](q @ rotm((.45, 0, 0))), V(-.45, 0, -.35), V(.45, .6, .35)), RS)
    return {'prop': p}
PROPS = ['pillar1', 'pillar2', 'wall1', 'wall2', 'rock1', 'rock2', 'rock3', 'brazier', 'tent', 'tree1', 'tree2', 'skull', 'relic1', 'relic2', 'relic3', 'ice1', 'ice2', 'obsid1', 'obsid2', 'tomb1', 'tomb2', 'tomb3', 'candle', 'lamp', 'cactus1', 'cactus2', 'jar', 'palm', 'dead1', 'dead2', 'fern1', 'fern2', 'spire1', 'spire2'] + ['crowd%d' % i for i in range(6)]
def make_prop(n): return n, glb('models/props/%s.glb' % n, prop(n))

# ---------- 讀資料並輸出 ----------
def units():
    s = open('scripts/data.gd', encoding='utf-8').read(); out = {}
    for blk, hero in (('CLASSES', True), ('ENEMIES', False)):
        b = s[s.index('const %s := {' % blk):]; b = b[:b.index('\n}\n')]
        for m in re.finditer(r'\n\t"(\w+)": \{"name"(.*?)(?=\n\t"\w+": \{"name"|\Z)', b, re.S):
            t = m[2]; g = lambda k, d='': (re.search(r'"%s": "(\w*)"' % k, t) or [0, d])[1]
            out[m[1]] = {'id': m[1], 'hero': hero, 'color': re.search(r'"color": Color\("(\w+)"\)', t)[1], 'weapon': g('weapon'), 'look': g('look', m[1]), 'elem': g('elem', 'phys'), 'boss': '"boss"' in t}
    return out
def make(u):
    P = {'wolf': quad, 'spider': spider, 'lizard': lizard, 'drake': lambda u: lizard(u, True), 'ghost': ghost, 'barrel': barrel, 'slime': slime}.get(u['look'], human)(u)
    order = {}; left = dict(P)  # 父節點先寫
    while left:
        for n in list(left):
            if not left[n].parent or left[n].parent in order: order[n] = left.pop(n)
    return u['id'], glb('models/%s.glb' % u['id'], order)
def job(n): return make(units()[n]) if n not in PROPS else make_prop(n)
if __name__ == '__main__':
    os.makedirs('models/props', exist_ok=True); U = units(); pick = sys.argv[1:] or list(U) + PROPS
    with ProcessPoolExecutor(min(6, len(pick))) as ex:
        for n, t in ex.map(job, pick): print(f'{n}:{t}', end='  ')
    print()
