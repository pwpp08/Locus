"""The tab bar's marks and the More tab's row icons, traced from the reference
screens. Both are line icons kept in their frame (registered in METRICS):

* The tab marks are read off a 100 px crop of the reference bar, one ref px a
  grid unit; `tab()` scales that to the frame so an `Icon(size: I.lg)` shows
  them at the reference's size (its marks are about 25 pt across).
* A settings row's icon fills the 100-unit frame edge to edge, as the
  reference's do at 24 pt, its line about 6 units.
"""

import math
import re

from metrics import METRICS
from shapes import cap, limb, poly

ROW = 6.0     # a settings icon's line
TAB = 7.6     # a tab mark's line (6 ref px)


def _paths(d):
    """M, L, Q, C and Z, absolute, as polylines."""
    out, cur = [], []
    tokens = re.findall(r'[MLQCZ]|-?\d+(?:\.\d+)?', d)
    i, cmd = 0, None

    def take(n):
        nonlocal i
        vals = [float(v) for v in tokens[i:i + n]]
        i += n
        return [(vals[k], vals[k + 1]) for k in range(0, n, 2)]

    while i < len(tokens):
        if tokens[i].isalpha():
            cmd = tokens[i]
            i += 1
        if cmd == 'M':
            if cur:
                out.append(cur)
            cur = take(2)
            cmd = 'L'
        elif cmd == 'L':
            cur += take(2)
        elif cmd == 'Q':
            p0, (p1, p2) = cur[-1], take(4)
            for k in range(1, 13):
                t = k / 12
                cur.append(tuple((1 - t) ** 2 * p0[j] + 2 * (1 - t) * t * p1[j] + t * t * p2[j]
                                 for j in (0, 1)))
        elif cmd == 'C':
            p0, (p1, p2, p3) = cur[-1], take(6)
            for k in range(1, 21):
                t = k / 20
                cur.append(tuple((1 - t) ** 3 * p0[j] + 3 * (1 - t) ** 2 * t * p1[j]
                                 + 3 * (1 - t) * t * t * p2[j] + t ** 3 * p3[j] for j in (0, 1)))
        elif cmd == 'Z':
            cur.append(cur[0])
            cmd = None
    if cur:
        out.append(cur)
    return out


def _xf(k=1.0, turn=0.0):
    a = math.radians(turn)

    def f(p):
        x, y = p[0] - 50, p[1] - 50
        x, y = x * math.cos(a) - y * math.sin(a), x * math.sin(a) + y * math.cos(a)
        return (50 + x * k, 50 + y * k)
    return f


def stroke(w, d, k=1.0, turn=0.0):
    f = _xf(k, turn)
    out = []
    for p in _paths(d):
        out += limb([f(q) for q in p], w * k / 2)
    return out


def fill(d, k=1.0, hole=False):
    f = _xf(k)
    return [(pts, hole) for p in _paths(d) for pts, _ in poly(*[f(q) for q in p])]


def ellipse(w, cx, cy, rx, ry=None, k=1.0, a0=0, a1=360):
    ry = ry or rx
    n = max(int(abs(a1 - a0) / 5), 2)
    pts = [(cx + rx * math.cos(math.radians(a0 + (a1 - a0) * i / n)),
            cy + ry * math.sin(math.radians(a0 + (a1 - a0) * i / n))) for i in range(n + 1)]
    f = _xf(k)
    return limb([f(q) for q in pts], w * k / 2)


def disc(cx, cy, r, hole=False):
    return [([(cx + r * math.cos(2 * math.pi * i / 40), cy + r * math.sin(2 * math.pi * i / 40))
              for i in range(40)], hole)]


def gear(cx, cy, r=12.5, teeth=8, hole=4.2):
    """The reference's solid gear badge: a toothed disc with a round hole."""
    pts = []
    for i in range(teeth * 4):
        a = 2 * math.pi * (i - .5) / (teeth * 4)
        rr = r if i % 4 in (0, 1) else r * .74
        pts.append((cx + rr * math.cos(a), cy + rr * math.sin(a)))
    return [(pts, False)] + disc(cx, cy, hole, True)


def icon(name, *parts):
    shapes = []
    for p in parts:
        shapes += p
    METRICS[name] = shapes


# ── the tab bar ────────────────────────────────────────────────────────────
K = 1.25   # ref px to frame units


def tab(name, *parts):
    icon(name, *parts)


tab('tabHome', stroke(TAB, 'M10 48 L50 11 L90 48', K),
    stroke(TAB, 'M21 53 L21 85 L79 85 L79 53', K),
    stroke(TAB, 'M35 64 L47 54 L53 60 L65 49', K))
HEART = 'M50.9 34.6 L42.6 26.8 Q36.2 21.6 29.7 24.2 L19.6 33.8 Q14.1 39.9 15.9 47.7 L47.2 80.7 Q50.9 84.2 54.6 80.7 L85.8 47.7 Q87.7 39.9 82.2 33.8 L72.0 24.2 Q65.6 21.6 59.2 26.8 Z'
tab('tabHealth', stroke(TAB, HEART, K),
    stroke(4.6, 'M36 55 L42 55 L46 44 L51 62 L55 51 L58 55 L65 55', K))
def humans(w):
    """The group of three in a line [w] wide, before `K`."""
    return (ellipse(w, 50, 37, 9.5, 12.5, K)
            + stroke(w, 'M29.0 79.6 L28.5 67.6 Q28.5 61.6 34.0 59.6 L50.0 53.1 L66.0 59.6 Q71.5 61.6 71.5 67.6 L71.0 79.6', K)
            + ellipse(w, 23.4, 43, 6, 8.5, K)
            + stroke(w, 'M22.0 51.1 L14.0 53.1 Q10.0 55.1 10.0 59.1 L10.0 62.1', K)
            + ellipse(w, 76.6, 43, 6, 8.5, K)
            + stroke(w, 'M78.0 51.1 L86.0 53.1 Q90.0 55.1 90.0 59.1 L90.0 62.1', K))


tab('tabHumans', humans(TAB))
tab('tabMore', stroke(TAB, 'M11 25 L89 25', K), stroke(TAB, 'M11 50 L89 50', K),
    stroke(TAB, 'M11 75 L89 75', K))


def _plate(x0, x1, y0, y1, r):
    return (f'M{x0 + r} {y0} L{x1 - r} {y0} Q{x1} {y0} {x1} {y0 + r} L{x1} {y1 - r} '
            f'Q{x1} {y1} {x1 - r} {y1} L{x0 + r} {y1} Q{x0} {y1} {x0} {y1 - r} '
            f'L{x0} {y0 + r} Q{x0} {y0} {x0 + r} {y0} Z')


# A dumbbell on the slant, in the same line as the others.
tab('tabStrength',
    *[stroke(TAB, d, K * .98, -45) for d in (
        _plate(14, 25, 36, 64, 4), _plate(25, 37, 27, 73, 4),
        _plate(63, 75, 27, 73, 4), _plate(75, 86, 36, 64, 4),
        'M37 50 L63 50', 'M7 50 L14 50', 'M86 50 L93 50')])

# ── the More tab's rows ────────────────────────────────────────────────────
icon('setAccount', ellipse(ROW, 50, 50, 47),
     ellipse(ROW, 50, 35, 12, 14.5),
     stroke(ROW, 'M27 77 L27 62 Q27 56 33 54 L44 51 Q50 54 56 51 L67 54 Q73 56 73 62 L73 77'))
icon('setDevice',
     stroke(ROW, 'M48 4 L27 4 C15 20 11 40 13 58 C15 70 21 80 30 81 L46 81'),
     stroke(ROW, 'M49 5 C44 22 41 40 41 58 C41 64 42 69 42 72'),
     stroke(ROW, 'M51 5 C60 13 66 28 67 45'),
     stroke(ROW, 'M16 57 L36 57'),
     gear(76.5, 76.5, 23, hole=7))
icon('setAppSettings',
     stroke(ROW, 'M42 18 L18 18 Q12 18 12 24 L12 89 Q12 95 18 95 L42 95'),
     stroke(ROW, 'M58 18 L74 18 Q80 18 80 24 L80 36'),
     stroke(ROW, 'M40 18 L42 18 C42 9 45 4 50 4 C55 4 58 9 58 18 L60 18'),
     stroke(ROW, 'M26 45 L65 45'), stroke(ROW, 'M26 59 L53 59'), stroke(ROW, 'M26 73 L41 73'),
     stroke(ROW, 'M52 93 L55 80 L84 51 Q89 47 93 51 Q97 56 93 60 L64 90 Z'))
icon('setPrivacy',
     stroke(ROW, 'M2 50 C20 25 34 15 50 15 C66 15 80 25 98 50 C80 75 66 85 50 85 C34 85 20 75 2 50 Z'),
     ellipse(8.5, 50, 50, 12.5))
icon('setFirstWeek',
     stroke(ROW, 'M3 32 L50 16 L98 34 L50 51 Z'), stroke(ROW, 'M3 32 L3 59'),
     stroke(ROW, 'M23 43 L23 75 L50 85 L73 75 L73 43'))
icon('setReports',
     stroke(ROW, _plate(8, 92, 6, 94, 13)),
     stroke(ROW, 'M33 74 L33 52'), stroke(ROW, 'M50 74 L50 30'), stroke(ROW, 'M67 74 L67 44'))
icon('setActivity', stroke(ROW, 'M2 54 L25 54 L36 20 L56 86 L68 46 L74 54 L98 54'))
icon('setNutrition',
     stroke(ROW, 'M18 6 L18 32'), stroke(ROW, 'M30 6 L30 32'), stroke(ROW, 'M42 6 L42 32'),
     stroke(ROW, 'M18 30 Q18 46 30 46 Q42 46 42 30'), stroke(ROW, 'M30 46 L30 94'),
     stroke(ROW, 'M70 94 L70 6 Q86 12 86 40 Q86 56 70 58'))
icon('setIssue',
     stroke(ROW, 'M34 34 Q34 26 50 26 Q66 26 66 34 L66 70 Q66 90 50 90 Q34 90 34 70 Z'),
     stroke(ROW, 'M40 26 Q40 12 50 12 Q60 12 60 26'), stroke(ROW, 'M50 40 L50 88'),
     stroke(ROW, 'M34 48 L14 44'), stroke(ROW, 'M66 48 L86 44'),
     stroke(ROW, 'M34 64 L12 64'), stroke(ROW, 'M66 64 L88 64'),
     stroke(ROW, 'M36 78 L16 86'), stroke(ROW, 'M64 78 L84 86'),
     stroke(ROW, 'M42 13 L34 4'), stroke(ROW, 'M58 13 L66 4'))
# The tab's group of three, in the rows' own line (`K` widens it again).
icon('setHumans', humans(ROW / K))
# App settings: the reference's activity-settings heart (a finer, dimmer line
# than its neighbours), its link, its solid bell and its export box.
icon('setActivitySettings',
     stroke(4.6, 'M44 84 L9 47 Q4 40 8 33 L19 21 Q27 14 35 20 L45 31 L56 20 '
                 'Q64 14 72 21 L82 33 Q86 41 80 51'),
     stroke(4.2, 'M25 48 L33 48 L40 61 L50 39 L55 47 L65 47'),
     gear(73.5, 73.5, 16.5, hole=5))
icon('setLink',
     stroke(ROW, 'M43 42.5 Q40 39.5 35 39.5 L22 39.5 Q9 39.5 9 53 Q9 66.5 22 66.5 L35 66.5 Q40 66.5 43 63.5'),
     stroke(ROW, 'M57 42.5 Q60 39.5 65 39.5 L78 39.5 Q91 39.5 91 53 Q91 66.5 78 66.5 L65 66.5 Q60 66.5 57 63.5'),
     stroke(ROW, 'M31 53.5 L72 53.5'))
icon('setBell',
     fill('M18 79 L18 76 L26 68 L26 42 Q26 20 51 19 Q76 20 76 42 L76 68 L84 76 L84 79 Z'),
     disc(51.5, 16, 5.8),
     fill('M43 83 L60 83 Q60 92 51.5 92 Q43 92 43 83 Z'))
icon('setExport',
     stroke(7.4, 'M31 15 L18 15 Q9 15 9 24 L9 86 Q9 95 18 95 L83 95 Q92 95 92 86 '
                 'L92 24 Q92 15 83 15 L72 15'),
     stroke(7.4, 'M51 2 L51 69'), stroke(7.4, 'M29 47 L51 69 L73 47'))

# ── food ───────────────────────────────────────────────────────────────────
# The day log's food pictures: solid silhouettes, as the reference's food
# tiles draw them, filling about four fifths of the frame.


def blob(cx, cy, rx, ry, turn=0.0, hole=False):
    a = math.radians(turn)
    pts = []
    for i in range(48):
        t = 2 * math.pi * i / 48
        x, y = rx * math.cos(t), ry * math.sin(t)
        pts.append((cx + x * math.cos(a) - y * math.sin(a),
                    cy + x * math.sin(a) + y * math.cos(a)))
    return [(pts, hole)]


icon('fEgg', fill('M50 9 C31 9 19 44 19 62 C19 81 33 93 50 93 C67 93 81 81 81 62 '
                  'C81 44 69 9 50 9 Z'))
icon('fFish', fill('M6 50 C20 30 46 25 64 37 L88 23 L82 50 L88 77 L64 63 '
                   'C46 75 20 70 6 50 Z'),
     disc(24, 46, 4, True))
icon('fDrumstick', blob(63, 37, 27, 21, -45),
     stroke(11, 'M50 52 L27 75'), disc(17, 76, 8), disc(25, 85, 8))
icon('fSteak', fill('M20 30 C30 12 70 9 85 27 C97 43 87 70 66 80 C46 90 21 87 13 70 '
                    'C7 56 12 42 20 30 Z'),
     disc(63, 41, 8.5, True))
icon('fDairy', fill('M28 8 L46 8 L46 22 C54 28 57 35 57 43 L57 92 L17 92 L17 43 '
                    'C17 35 20 28 28 22 Z'),
     fill('M61 60 L95 60 C95 78 86 92 78 92 C70 92 61 78 61 60 Z'))
icon('fApple', fill('M50 31 C40 22 17 22 13 46 C9 70 27 94 41 92 C45 91 48 89 50 89 '
                    'C52 89 55 91 59 92 C73 94 91 70 87 46 C83 22 60 22 50 31 Z'),
     stroke(6, 'M50 30 L53 12'),
     fill('M56 21 C62 9 76 7 83 11 C77 22 66 25 56 21 Z'))
icon('fCherries', disc(29, 73, 17), disc(70, 76, 17),
     stroke(5, 'M29 58 C33 38 47 19 63 10'), stroke(5, 'M69 61 C67 40 65 24 63 10'))
icon('fBanana', fill('M9 24 C11 74 58 98 95 75 L90 58 C60 70 36 54 31 22 Z'),
     stroke(7, 'M20 24 L17 9'))
icon('fCarrot', fill('M14 92 L56 38 C63 30 76 31 79 40 C82 48 76 54 70 58 Z'),
     stroke(6, 'M72 33 L86 14'), stroke(6, 'M76 37 L95 31'), stroke(6, 'M70 31 L70 10'))
icon('fBread', fill('M19 92 L19 41 C6 37 7 9 31 9 L69 9 C93 9 94 37 81 41 '
                    'L81 92 Z'))
icon('fCroissant', fill('M38 24 C44 21 56 21 62 24 L58 70 L42 70 Z'),
     fill('M34 28 L39 70 L24 72 C18 60 20 40 34 28 Z'),
     fill('M66 28 L61 70 L76 72 C82 60 80 40 66 28 Z'),
     fill('M20 38 L21 72 C12 76 6 76 4 70 C4 58 10 46 20 38 Z'),
     fill('M80 38 L79 72 C88 76 94 76 96 70 C96 58 90 46 80 38 Z'))
icon('fBowl', fill('M7 47 L93 47 C93 73 74 89 50 89 C26 89 7 73 7 47 Z'),
     fill('M19 41 C21 26 39 18 50 26 C61 16 81 24 81 41 Z'))
icon('fSalad', fill('M12 88 C8 42 40 10 92 9 C92 60 60 92 12 88 Z'))
icon('fCup', fill('M10 34 L70 34 L66 80 C65 88 60 92 52 92 L28 92 C20 92 15 88 14 80 Z'),
     stroke(7, 'M71 45 C88 45 89 66 69 69'),
     stroke(5, 'M30 24 C26 18 34 14 30 6'), stroke(5, 'M48 24 C44 18 52 14 48 6'))
icon('fGlass', fill('M22 24 L78 24 L69 93 L31 93 Z'), stroke(5, 'M56 24 L64 6 L78 6'))
icon('fWine', fill('M27 7 L73 7 C75 34 66 51 50 53 C34 51 25 34 27 7 Z'),
     stroke(6.5, 'M50 52 L50 87'), stroke(6.5, 'M31 90 L69 90'))
icon('fBeer', fill('M14 26 L64 26 L64 93 L14 93 Z'),
     stroke(8, 'M66 40 L80 40 Q86 40 86 46 L86 66 Q86 72 80 72 L66 72'),
     disc(20, 20, 9), disc(36, 15, 10), disc(53, 19, 10))
icon('fPizza', fill('M50 95 L8 16 C34 3 66 3 92 16 Z'),
     disc(43, 34, 6.5, True), disc(60, 53, 5.5, True), disc(46, 68, 4.5, True))
icon('fBurger', fill('M9 45 C9 15 91 15 91 45 Z'),
     stroke(11, 'M13 57 L87 57'),
     fill('M11 69 L89 69 L89 76 C89 86 81 91 73 91 L27 91 C19 91 11 86 11 76 Z'))
icon('fSandwich', fill('M8 82 L50 12 L92 82 Z'))
icon('fCake', fill('M9 52 L91 30 L91 91 L9 91 Z'), disc(70, 21, 8))
icon('fCookie', disc(50, 50, 43),
     disc(35, 34, 6, True), disc(62, 30, 5, True), disc(66, 60, 6.5, True),
     disc(38, 66, 5.5, True), disc(51, 48, 4, True))
icon('fIceCream', disc(50, 36, 25), fill('M29 52 L71 52 L50 97 Z'))
icon('fNut', disc(38, 36, 24), disc(62, 64, 24))
icon('fCutlery', stroke(7, 'M18 6 L18 32'), stroke(7, 'M30 6 L30 32'), stroke(7, 'M42 6 L42 32'),
     fill('M14 28 L46 28 C46 42 40 48 30 48 C20 48 14 42 14 28 Z'),
     stroke(9, 'M30 46 L30 93'),
     fill('M64 94 L64 6 C82 10 88 26 88 44 C88 58 80 62 74 62 L74 94 Z'))
