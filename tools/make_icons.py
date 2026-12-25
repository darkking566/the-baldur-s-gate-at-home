"""產生 icons/*.svg。白色圖形，遊戲裡再依屬性上色。執行：python tools/make_icons.py"""
import math, os
F = 'fill="#fff"'
S = 'fill="none" stroke="#fff" stroke-width="{}" stroke-linecap="round" stroke-linejoin="round"'
def p(d, a=F): return f'<path d="{d}" {a}/>'
def s(d, w=5): return p(d, S.format(w))
def c(x, y, r, a=F): return f'<circle cx="{x}" cy="{y}" r="{r}" {a}/>'
def rot(g, deg, x=32, y=32): return f'<g transform="rotate({deg} {x} {y})">{g}</g>'
def star(n, R, r, x=32, y=32, off=-90):
    pts = []
    for i in range(n * 2):
        a = math.radians(off + i * 180 / n); q = R if i % 2 == 0 else r
        pts.append(f'{x + math.cos(a) * q:.1f},{y + math.sin(a) * q:.1f}')
    return f'<polygon points="{" ".join(pts)}" {F}/>'
SWORD = p('M29 6 L32 2 L35 6 L36 40 L28 40 Z') + p('M20 41 H44 V46 H20 Z') + p('M29.500 47 H34.500 V58 H29.500 Z') + c(32, 60, 3.5)
DAG = p('M29 14 L32 8 L35 14 L35.500 38 L28.500 38 Z') + p('M23 39 H41 V43 H23 Z') + p('M30 44 H34 V54 H30 Z')
ARROW = s('M10 54 L48 16', 5) + p('M56 8 L38 13 L51 26 Z') + s('M10 54 L10 44 M10 54 L20 54', 4)
FIRE = p('M33 3 C36 15 51 21 51 39 C51 52 42 61 32 61 C21 61 13 52 13 40 C13 31 19 27 21 18 C26 21 27 25 27 29 C33 23 35 13 33 3 Z M32 55 C38 55 41 50 41 45 C41 38 35 36 34 29 C29 34 23 39 23 46 C23 51 27 55 32 55 Z', F + ' fill-rule="evenodd"')
SKULL = p('M32 5 C16 5 8 16 8 29 C8 38 12 43 18 46 L18 55 H46 L46 46 C52 43 56 38 56 29 C56 16 48 5 32 5 Z M22 25 A6.500 6.500 0 1 1 21.900 25 Z M42 25 A6.500 6.500 0 1 1 41.900 25 Z M32 37 L36 45 H28 Z', F + ' fill-rule="evenodd"') + ''.join(p(f'M{x} 57 h5 v5 h-5 Z') for x in (20, 29.5, 39))
HEART = 'M32 57 C8 40 5 28 8 19 C12 8 26 8 32 19 C38 8 52 8 56 19 C59 28 56 40 32 57 Z'
SHIELD = 'M32 4 L55 12 C55 34 50 49 32 60 C14 49 9 34 9 12 Z'
I = {
 'sword': rot(SWORD, 45), 'swords': rot(SWORD, 42) + rot(SWORD, -42), 'daggers': rot(DAG, 38, 32, 36) + rot(DAG, -38, 32, 36),
 'axe': rot(p('M29.500 6 H34.500 V60 H29.500 Z') + p('M35 9 C48 6 56 14 56 24 C56 32 50 36 35 32 Z') + p('M29 12 L20 16 V26 L29 29 Z'), 30),
 'hammer': rot(p('M29 24 H35 V61 H29 Z') + p('M14 6 H50 L54 12 V20 L50 26 H14 L10 20 V12 Z'), 35),
 'heart': p(HEART), 'shield': p(SHIELD + ' M32 12 V51 C43 43 47 33 47 18 Z', F + ' fill-rule="evenodd"'),
 'hourglass': p('M14 5 H50 V11 H47 C47 22 40 27 36 32 C40 37 47 42 47 53 H50 V59 H14 V53 H17 C17 42 24 37 28 32 C24 27 17 22 17 11 H14 Z M23 11 C24 19 40 19 41 11 Z M23 53 H41 C40 46 32 42 32 40 C32 42 24 46 23 53 Z', F + ' fill-rule="evenodd"'),
 'down': c(17, 42, 7) + p('M25 38 L48 42 L58 50 L56 55 L44 50 L25 51 Z') + s('M32 6 V26 M23 18 L32 27 L41 18', 5),
 'roar': p('M4 25 C11 8 26 10 32 16 C38 10 53 8 60 25 C60 45 48 59 32 59 C16 59 4 45 4 25 Z M11 26 C18 19 26 19 32 23 C38 19 46 19 53 26 C51 43 43 52 32 52 C21 52 13 43 11 26 Z', F + ' fill-rule="evenodd"') + p('M16 21 L21 38 L27 20 Z M37 20 L43 38 L48 21 Z M28.500 21 L32 30 L35.500 21 Z M19 48 L24 38 L29 53 Z M35 53 L40 38 L45 48 Z'),
 'skull': SKULL, 'arrow': ARROW, 'arrows': f'<g transform="translate(-6 -6) scale(.8)">{ARROW}</g><g transform="translate(18 -4) scale(.7)">{ARROW}</g><g transform="translate(8 20) scale(.7)">{ARROW}</g>',
 'swirl': s('M32 32 C32 26 41 26 41 34 C41 44 24 46 21 34 C18 18 38 11 48 22 C58 34 50 54 32 56 C18 57 8 47 8 33', 5.5),
 'fist': p('M14 26 C14 20 21 20 22 24 C22 16 31 16 31.500 22 C32 15 41 16 41 22 C42 17 50 18 50 25 V40 C50 51 43 58 32 58 C22 58 17 52 15 44 L12 36 C11 31 18 29 21 34 L24 38 H36') + s('M22 24 V33 M31.500 22 V33 M41 22 V33', 1.5).replace('#fff', '#000'),
 'drop': p('M32 4 C40 20 52 29 52 42 C52 53 43 61 32 61 C21 61 12 53 12 42 C12 29 24 20 32 4 Z M22 41 C21 49 26 54 32 54 C26 51 24 47 22 41 Z', F + ' fill-rule="evenodd"'),
 'quake': p('M4 42 H20 L26 30 L33 52 L40 22 L46 42 H60 V48 H42 L40 41 L33 63 L25 45 L23 48 H4 Z') + star(4, 9, 3, 16, 16) + star(4, 7, 2.5, 48, 11),
 'eye': p('M3 32 C14 15 24 11 32 11 C40 11 50 15 61 32 C50 49 40 53 32 53 C24 53 14 49 3 32 Z M32 19 A13 13 0 1 0 32.100 19 Z', F + ' fill-rule="evenodd"') + c(32, 32, 6.5),
 'moon': p('M42 5 C22 6 9 20 11 37 C13 53 29 63 46 57 C35 54 27 45 27 32 C27 20 33 10 42 5 Z') + star(4, 9, 2.6, 47, 26),
 'cloud': c(20, 36, 13) + c(35, 26, 16) + c(48, 38, 11) + p('M12 36 H56 V49 H16 Z') + c(22, 56, 3) + c(36, 57, 4) + c(48, 55, 2.5),
 'burst': star(9, 30, 13), 'target': c(32, 32, 24, S.format(5)) + c(32, 32, 11, S.format(5)) + s('M32 2 V14 M32 50 V62 M2 32 H14 M50 32 H62', 5) + c(32, 32, 3),
 'chain': rot(''.join(f'<rect x="{x}" y="{y}" width="{w}" height="{h}" rx="6" {S.format(5)}/>' for x, y, w, h in ((24, 4, 16, 22), (29.5, 21, 5, 22), (24, 38, 16, 22))), 40),
 'paw': f'<ellipse cx="32" cy="44" rx="15" ry="12.500" {F}/>' + ''.join(f'<ellipse cx="{x}" cy="{y}" rx="5.800" ry="8" transform="rotate({r} {x} {y})" {F}/>' for x, y, r in ((12, 30, -25), (24, 16, -8), (40, 16, 8), (52, 30, 25))),
 'bomb': c(28, 40, 20) + p('M35 17 L45 27 L49 23 L39 13 Z') + s('M46 17 C49 10 54 9 57 12', 4) + star(6, 7, 3, 57, 9),
 'fire': FIRE, 'star': star(4, 30, 8.5), 'bolt': p('M38 2 L12 36 H28 L22 62 L52 25 H35 Z'),
 'meteor': c(23, 42, 15) + s('M35 30 L58 6 M24 23 L42 5 M42 41 L60 23', 5.5),
 'snow': ''.join(rot(s('M32 32 V5 M24 9 L32 17 L40 9', 4.5), a) for a in range(0, 360, 60)),
 'cross': p('M25 5 H39 V25 H59 V39 H39 V59 H25 V39 H5 V25 H25 Z'),
 'sun': c(32, 32, 12) + ''.join(rot(p('M28.500 15 L32 3 L35.500 15 Z'), a) for a in range(0, 360, 45)),
 'banner': p('M12 3 H17 V62 H12 Z') + p('M19 7 H56 L46 22 L56 37 H19 Z') + c(14.5, 4, 4),
 'hand': p('M22 60 C14 50 9 42 7 35 C6 30 12 28 15 33 L19 39 V13 C19 7 27 7 27 13 V29 V7 C27 1 35 1 35 7 V29 V10 C35 4 43 4 43 10 V31 V17 C43 11 51 11 51 17 V42 C51 52 47 56 45 60 Z'),
 'horns': p('M22 58 C16 48 16 38 21 32 C9 31 3 20 7 5 C12 15 19 20 27 24 H37 C45 20 52 15 57 5 C61 20 55 31 43 32 C48 38 48 48 42 58 L32 52 Z M26 38 L31 42 L25 43 Z M38 38 L33 42 L39 43 Z', F + ' fill-rule="evenodd"'),
 'wind': s('M4 24 H38 C50 24 50 8 39 8 C33 8 31 13 33 17', 5) + s('M4 34 H50 C62 34 61 51 50 50 C45 50 43 46 45 42', 5) + s('M4 44 H30 C39 44 38 57 30 56', 5),
 'fang': p('M8 8 C22 15 42 15 56 8 C55 18 52 22 48 24 L43 58 L36 25 H28 L21 58 L16 24 C12 22 9 18 8 8 Z'),
 'boot': p('M19 5 H40 L38 34 C47 38 58 41 58 51 V54 H17 C17 38 21 24 19 5 Z') + p('M16 56 H58 V61 H16 Z'),
 'back': p('M29 9 L6 29 L29 49 V37 C42 36 51 41 57 55 C58 36 48 22 29 21 Z'),
 'potion': p('M24 3 H40 V9 H37 V22 C48 26 54 34 54 43 C54 54 45 61 32 61 C19 61 10 54 10 43 C10 34 16 26 27 22 V9 H24 Z M18 41 C24 37 30 45 36 41 C40 38.500 43 39 46 41 C45 34 39 30 32 28 C25 30 19 34 18 41 Z', F + ' fill-rule="evenodd"'),
 'scroll': p('M14 5 H48 C55 5 57 10 57 16 H47 V48 C47 55 44 60 37 60 H12 C6 60 5 54 6 49 H16 V12 C16 8 15 6 14 5 Z M23 19 H40 V23 H23 Z M23 29 H40 V33 H23 Z M23 39 H36 V43 H23 Z', F + ' fill-rule="evenodd"'),
 'coin': c(32, 32, 27, S.format(5)) + star(5, 16, 7), 'gear': star(8, 30, 21, 32, 32, 0) + c(32, 32, 9, 'fill="#000"'),
 'dice': p('M32 3 L58 17 V46 L32 61 L6 46 V17 Z M32 15 L16 41 H48 Z', F + ' fill-rule="evenodd"'), 'book': p('M6 11 C16 7 26 9 30 14 V57 C25 52 16 51 6 54 Z M58 11 C48 7 38 9 34 14 V57 C39 52 48 51 58 54 Z'),
 'crown': p('M7 50 L4 17 L19 30 L32 8 L45 30 L60 17 L57 50 Z') + p('M8 53 H56 V60 H8 Z'), 'tent': p('M32 6 L60 57 H40 L32 36 L24 57 H4 Z') + s('M27 3 L32 9 L37 3', 3),
}
def g(body, x, y, k): return f'<g transform="translate({x} {y}) scale({k})">{body}</g>'
FIST, HAND, DROP, SNOW, AXE = I['fist'], I['hand'], p('M32 4 C40 20 52 29 52 42 C52 53 43 61 32 61 C21 61 12 53 12 42 C12 29 24 20 32 4 Z'), I['snow'], I['axe']
HOLE = 'fill="#000"'
I.update({  # 同一職業的技能列裡不能出現兩個一樣的圖，所以這些各畫一個
 'push': g(rot(HAND, 90), -4, 8, .75) + s('M44 14 L58 32 L44 50', 6),
 'lift': c(20, 47, 7.5) + p('M28 44 L50 47 L60 54 L58 59 L46 55 L28 57 Z') + s('M36 36 V8 M24 19 L36 7 L48 19', 6),
 'jug': p('M24 4 H40 V12 L37 16 C50 22 54 34 51 46 C49 56 43 60 32 60 C21 60 15 56 13 46 C10 34 14 22 27 16 L24 12 Z M32 27 C36 35 41 38 41 44 C41 50 37 53 32 53 C27 53 23 50 23 44 C23 38 28 35 32 27 Z', F + ' fill-rule="evenodd"') + s('M50 24 C61 24 61 38 53 40', 4),
 'ether': p('M25 4 H39 V9 H37 V23 L55 52 C58 57 55 61 50 61 H14 C9 61 6 57 9 52 L27 23 V9 H25 Z M32 30 L35 41 L46 45 L35 49 L32 58 L29 49 L18 45 L29 41 Z', F + ' fill-rule="evenodd"'),
 'venom': rot(DAG, 30, 24, 34) + g(DROP, 36, 28, .46) + g(DROP, 50, 12, .22),
 'blast': g(ARROW, -6, 12, .82) + star(8, 19, 8, 44, 20),
 'flames': g(FIRE, -3, 22, .6) + g(FIRE, 29, 22, .6) + g(FIRE, 13, 1, .62),
 'blizzard': g(SNOW, -2, -2, .6) + g(SNOW, 32, 12, .5) + g(SNOW, 6, 34, .46),
 'bless': s('M12 14 C12 4 52 4 52 14 C52 24 12 24 12 14 Z', 5) + star(4, 20, 6, 32, 42),
 'dome': s('M6 52 C6 -4 58 -4 58 52', 5) + s('M3 57 H61', 5) + p('M29 20 H35 V29 H44 V35 H35 V50 H29 V35 H20 V29 H29 Z'),
 'drain': g(p(HEART), 14, -3, .78) + g(DROP, 2, 32, .32) + g(DROP, 17, 42, .32) + g(DROP, 34, 45, .28),
 'pact': p(HEART) + p('M34 14 L25 29 L35 34 L28 53 L45 31 L34 26 Z', HOLE),
 'grasp': ''.join(s(f'M{x} 62 C{x - 8 * k} 44 {x + 9 * k} 34 {x + 3 * k} {y} C{x} {y - 9} {x - 9 * k} {y - 5} {x - 6 * k} {y + 3}', 6) for x, y, k in ((14, 24, 1), (32, 12, 1), (50, 24, -1))),
 'fists': g(FIST, 20, -2, .68) + g(FIST, 6, 24, .62) + s('M4 10 H18 M2 20 H14 M50 48 H62 M50 57 H58', 4),
 'beam': c(12, 32, 9) + p('M22 25 L62 14 V50 L22 39 Z') + p('M30 30 L62 24 V28 L30 32 Z M30 34 L62 37 V41 L30 36 Z', HOLE),
 'fan': g(rot(DAG, -42, 32, 58) + rot(DAG, 0, 32, 58) + rot(DAG, 42, 32, 58), 5, 3, .85),
 'rage': star(12, 31, 22) + g(FIST, 13, 12, .58).replace('#fff', '#000'),
 'bloodcut': g(AXE, -5, -3, .86) + g(DROP, 38, 34, .42),
 'launch': g(FIST, 12, 24, .64) + s('M14 20 L32 5 L50 20', 6) + s('M6 40 V56 M58 40 V56', 4),
 'smite': g(I['hammer'], 2, 14, .78) + star(8, 15, 6, 46, 17),
 'ambush': g(rot(DAG, 38, 32, 36) + rot(DAG, -38, 32, 36), 6, 14, .8) + g(I['moon'], 34, -2, .48),
 'missile': star(4, 19, 5.5, 44, 20) + star(4, 11, 3.5, 20, 36) + star(4, 11, 3.5, 42, 49) + s('M4 58 L13 46 M22 61 L33 54 M12 24 L26 21', 4),
 'pierce': g(ARROW, 0, 0, 1) + s('M22 22 C32 18 46 32 42 42', 5) + s('M14 30 C22 28 36 42 34 50', 4),
 'helm': p('M32 4 C16 4 9 16 9 30 V52 L25 60 V38 L15 32 V27 H49 V32 L39 38 V60 L55 52 V30 C55 16 48 4 32 4 Z') + p('M29.500 28 H34.500 V44 H29.500 Z'),
 'plate': p('M20 5 L8 12 L5 26 L14 30 V50 C18 57 25 60 32 60 C39 60 46 57 50 50 V30 L59 26 L56 12 L44 5 C42 13 22 13 20 5 Z M30 20 V52 H34 V20 Z M18 38 H28 V42 H18 Z M36 38 H46 V42 H36 Z', F + ' fill-rule="evenodd"'),
 'belt': p('M2 22 H20 V42 H2 Z M44 22 H62 V42 H44 Z') + p('M18 16 H46 V48 H18 Z M24 22 V42 H40 V22 Z', F + ' fill-rule="evenodd"') + p('M30 29 H48 V35 H30 Z'),
 'glove': p('M20 34 V12 C20 7 26 7 26 12 V8 C26 3 33 3 33 8 V10 C33 5 40 5 40 10 V14 C40 10 46 10 46 15 V40 H18 L8 28 C6 23 12 20 15 25 Z') + p('M17 44 H48 V61 H17 Z M22 50 V55 H43 V50 Z', F + ' fill-rule="evenodd"'),
 'ring': c(32, 40, 17, S.format(6)) + p('M22 4 H42 L49 12 L32 26 L15 12 Z'),
 'amulet': s('M10 4 C10 24 20 34 32 36 C44 34 54 24 54 4', 4) + p('M32 32 L46 46 L32 62 L18 46 Z M32 40 L26 46 L32 53 L38 46 Z', F + ' fill-rule="evenodd"'),
 'mask': p('M8 10 C22 4 42 4 56 10 C58 34 50 52 32 61 C14 52 6 34 8 10 Z M15 27 C20 22 26 24 28 31 C22 34 17 32 15 27 Z M49 27 C44 22 38 24 36 31 C42 34 47 32 49 27 Z', F + ' fill-rule="evenodd"'),
 'comet': star(5, 19, 8, 22, 42) + s('M34 28 L58 4 M40 38 L60 20 M24 22 L42 5', 4.5),
 'sands': p('M12 4 H52 V10 H12 Z M12 54 H52 V60 H12 Z M17 12 H47 L34 32 L47 52 H17 L30 32 Z M25 49 H39 L32 38 Z', F + ' fill-rule="evenodd"') + s('M4 32 A28 28 0 0 1 9 16 M60 32 A28 28 0 0 1 55 48', 4),
 'portal': s('M32 4 C50 4 54 20 54 32 C54 44 50 60 32 60 C14 60 10 44 10 32 C10 20 14 4 32 4 Z', 5) + p('M32 14 L43 32 L32 50 L21 32 Z'),
 'surge': s('M12 30 L32 10 L52 30', 7) + s('M12 46 L32 26 L52 46', 7) + s('M12 62 L32 42 L52 62', 5),
})
I.update({
 'vial': p('M22 4 H42 V10 H39 V24 L50 50 C52 56 48 61 42 61 H22 C16 61 12 56 14 50 L25 24 V10 H22 Z') + p('M29.5 32 H34.5 V39 H41 V44 H34.5 V52 H29.5 V44 H23 V39 H29.5 Z', HOLE),
 'flash': star(4, 30, 7) + star(4, 17, 5, 32, 32, -45) + c(32, 32, 5, HOLE),
 'smoke': c(18, 42, 12) + c(34, 36, 15) + c(48, 44, 11) + c(28, 18, 8) + c(43, 12, 5) + c(17, 26, 4) + p('M8 48 H58 V56 H8 Z'),
})
os.makedirs('icons', exist_ok=True)
for k, g in I.items():
    open(f'icons/{k}.svg', 'w').write(f'<svg xmlns="http://www.w3.org/2000/svg" width="96" height="96" viewBox="0 0 64 64">{g}</svg>')
cells = ''.join(f'<g transform="translate({(i % 12) * 76 + 6} {(i // 12) * 76 + 6})">{g}</g>' for i, g in enumerate(I.values()))
if os.environ.get('SHEET'):
    open(os.environ['SHEET'], 'w').write(f'<svg xmlns="http://www.w3.org/2000/svg" width="920" height="320" style="background:#222"><rect width="920" height="320" fill="#222"/>{cells}</svg>')
print(len(I), 'icons')
