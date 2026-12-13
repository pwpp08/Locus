"""Drawing primitives for the activity pictograms, on a 100x100 canvas
(y down). A shape is a list of (points, is_hole) contours; overlapping solid
contours merge under the font's non-zero fill."""

import math

# The figure's build: one place to make the whole set heavier or lighter.
HEAD = 6.9          # half the head's height; it is a little narrower
CHEST, WAIST, HIPS = 6.3, 4.4, 5.2
ARM = (3.5, 2.2)
LEG = (4.8, 2.5)
HAND = 2.5
FOOT = (2.5, 1.7, 5.4)   # ankle radius, toe radius, length
NECK = 1.5          # clear space between head and chest

def _circle(x, y, r, n=40):
    return [(x + r * math.cos(2 * math.pi * i / n),
             y + r * math.sin(2 * math.pi * i / n)) for i in range(n)]


def _hull(pts):
    pts = sorted(set((round(x, 3), round(y, 3)) for x, y in pts))
    if len(pts) < 3:
        return pts

    def cross(o, a, b):
        return (a[0] - o[0]) * (b[1] - o[1]) - (a[1] - o[1]) * (b[0] - o[0])

    lower, upper = [], []
    for p in pts:
        while len(lower) >= 2 and cross(lower[-2], lower[-1], p) <= 0:
            lower.pop()
        lower.append(p)
    for p in reversed(pts):
        while len(upper) >= 2 and cross(upper[-2], upper[-1], p) <= 0:
            upper.pop()
        upper.append(p)
    return lower[:-1] + upper[:-1]


def disc(x, y, r):
    return [(_circle(x, y, r), False)]


def cap(p0, p1, r0, r1):
    return [(_hull(_circle(*p0, r0, 24) + _circle(*p1, r1, 24)), False)]


def limb(pts, r0, r1=None):
    """A chain of tapered capsules, the radius running r0 -> r1 along it."""
    r1 = r0 if r1 is None else r1
    lens = [math.dist(a, b) for a, b in zip(pts, pts[1:])]
    total = sum(lens) or 1
    out, run = [], 0
    for a, b, n in zip(pts, pts[1:], lens):
        ra = r0 + (r1 - r0) * run / total
        run += n
        rb = r0 + (r1 - r0) * run / total
        out += cap(a, b, ra, rb)
    return out


def line(w, *pts):
    return limb(list(pts), (w * .86 if w >= 3 else w) / 2)


def poly(*pts):
    return [(list(pts), False)]


def rect(x, y, w, h, r=0):
    if r <= 0:
        return poly((x, y), (x + w, y), (x + w, y + h), (x, y + h))
    pts = []
    for cx, cy in ((x + r, y + r), (x + w - r, y + r),
                   (x + w - r, y + h - r), (x + r, y + h - r)):
        pts += _circle(cx, cy, r, 20)
    return [(_hull(pts), False)]


def ring(x, y, r, w):
    """A stroked circle of radius r (to the stroke's middle)."""
    return [(_circle(x, y, r + w / 2, 48), False),
            (_circle(x, y, max(r - w / 2, .1), 48), True)]


def oval(x, y, rx, ry, w, tilt=0):
    """A stroked ellipse."""
    t = math.radians(tilt)

    def pt(a, ax, ay):
        px, py = ax * math.cos(a), ay * math.sin(a)
        return (x + px * math.cos(t) - py * math.sin(t),
                y + px * math.sin(t) + py * math.cos(t))

    n = 48
    out = [pt(2 * math.pi * i / n, rx + w / 2, ry + w / 2) for i in range(n)]
    hole = [pt(2 * math.pi * i / n, rx - w / 2, ry - w / 2) for i in range(n)]
    return [(out, False), (hole, True)]


def arc(x, y, r, a0, a1, w):
    """Degrees, 0 to the right, growing clockwise on screen."""
    n = max(int(abs(a1 - a0) / 8), 2)
    pts = [(x + r * math.cos(math.radians(a0 + (a1 - a0) * i / n)),
            y + r * math.sin(math.radians(a0 + (a1 - a0) * i / n)))
           for i in range(n + 1)]
    return line(w, *pts)


def curve(w, p0, p1, p2, n=16):
    """A quadratic Bezier stroke."""
    pts = []
    for i in range(n + 1):
        t = i / n
        pts.append(tuple((1 - t) ** 2 * p0[k] + 2 * (1 - t) * t * p1[k]
                         + t * t * p2[k] for k in (0, 1)))
    return line(w, *pts)


def head(x, y, r=HEAD, toward=(0, -1)):
    """An upright oval, turned to follow the spine."""
    n = math.hypot(*toward) or 1
    ux, uy = toward[0] / n, toward[1] / n
    pts = []
    for i in range(40):
        a = 2 * math.pi * i / 40
        along, across = r * math.cos(a), r * .9 * math.sin(a)
        pts.append((x + ux * along - uy * across, y + uy * along + ux * across))
    return [(pts, False)]


def _toward(p, q, t):
    return (p[0] + (q[0] - p[0]) * t, p[1] + (q[1] - p[1]) * t)


def _front(neck, hip, c, d):
    """Whether the figure faces the reader: upright, legs mirrored."""
    if not (c and d) or abs(neck[0] - hip[0]) > 4:
        return False
    for i in (0, -1):
        l, r = c[i][0] - hip[0], d[i][0] - hip[0]
        if l * r >= 0 or abs(abs(l) - abs(r)) > 3 or abs(c[i][1] - d[i][1]) > 4:
            return False
    return True


def foot(hip, knee, ankle, k=1.0, front=False):
    """A shoe off the shin, toes the way the knee bends."""
    sx, sy = ankle[0] - knee[0], ankle[1] - knee[1]
    n = math.hypot(sx, sy)
    if n < 6:
        return []
    ux, uy = sx / n, sy / n
    lx, ly = ankle[0] - hip[0], ankle[1] - hip[1]
    ll = math.hypot(lx, ly) or 1
    t = ((knee[0] - hip[0]) * lx + (knee[1] - hip[1]) * ly) / (ll * ll)
    bend = knee[0] - (hip[0] + lx * t)
    ahead = bend if abs(bend) > 1.5 and not front else (ankle[0] - hip[0] or 1)
    px, py = -uy, ux
    if px * ahead < 0 or (abs(px) < .25 and py > 0):
        px, py = -px, -py
    dx, dy = px * .85 + ux * .3, py * .85 + uy * .3
    m = math.hypot(dx, dy)
    r0, r1, length = FOOT
    toe = (ankle[0] + dx / m * length * k, ankle[1] + dy / m * length * k)
    return cap(ankle, toe, r0 * k, r1 * k)


def fig(h, neck, hip, a=None, b=None, c=None, d=None, k=1.0, feet=True, hands=True):
    """A person: head centre, neck, hip, then each limb as (middle, end).
    a/b are arms from the shoulders, c/d legs from the hips; k scales the
    thickness."""
    out = []
    top = neck
    spine = math.dist(neck, hip) or 1
    if h:
        short = HEAD * k + CHEST * k + NECK - math.dist(h, neck)
        if short > 0:
            top = _toward(neck, hip, min(short / spine, .3))
        out += head(h[0], h[1], HEAD * k, (h[0] - top[0], h[1] - top[1]))
    waist = _toward(top, hip, .64)
    out += cap(top, waist, CHEST * k, WAIST * k) + cap(waist, hip, WAIST * k, HIPS * k)
    sh = _toward(top, hip, .06)
    front = _front(neck, hip, c, d)
    wide = 4.4 * k if front else 0
    if front:
        out += cap((sh[0] - wide, sh[1]), (sh[0] + wide, sh[1]), 3.6 * k, 3.6 * k)
    for arm in (a, b):
        if arm:
            side = math.copysign(wide, arm[0][0] - sh[0])
            out += limb([(sh[0] + side, sh[1]), *arm], ARM[0] * k, ARM[1] * k)
            if hands:
                out += disc(*arm[-1], HAND * k)
    for leg in (c, d):
        if leg:
            side = math.copysign(2.4 * k, leg[-1][0] - hip[0]) if front else 0
            start = (hip[0] + side, hip[1])
            out += limb([start, *leg], LEG[0] * k, LEG[1] * k)
            if feet:
                out += foot(start, leg[-2] if len(leg) > 1 else start, leg[-1], k, front)
    return out


def shift(shapes, dx=0, dy=0, s=1.0, mirror=False):
    def m(p):
        x, y = p
        if mirror:
            x = 100 - x
        return (x * s + dx, y * s + dy)

    return [([m(p) for p in pts], hole) for pts, hole in shapes]


def waves(y, x0=8, x1=92, amp=3.2, w=5, period=21):
    pts = []
    x = x0
    while x <= x1:
        pts.append((x, y + amp * math.sin((x - x0) / period * 2 * math.pi)))
        x += 2
    return line(w, *pts)


def ball(x, y, r=7):
    return disc(x, y, r)


def barbell(y, x0=8, x1=92, plate=13, w=4.5):
    out = line(w, (x0, y), (x1, y))
    for x, h in ((x0 + 4, plate * .7), (x0 + 11, plate),
                 (x1 - 11, plate), (x1 - 4, plate * .7)):
        out += line(5, (x, y - h), (x, y + h))
    return out


def dumbbell(x, y, half=8, plate=5.5):
    return (line(3.6, (x - half, y), (x + half, y))
            + line(5, (x - half, y - plate), (x - half, y + plate))
            + line(5, (x + half, y - plate), (x + half, y + plate)))


def racket(hand, tip, rx=9, ry=11.5):
    dx, dy = tip[0] - hand[0], tip[1] - hand[1]
    n = math.hypot(dx, dy)
    ux, uy = dx / n, dy / n
    cx, cy = tip[0] + ux * ry, tip[1] + uy * ry
    tilt = math.degrees(math.atan2(uy, ux)) - 90
    return line(3.6, hand, tip) + oval(cx, cy, rx, ry, 3.6, tilt)


def wheel(x, y, r, w=4.6):
    return ring(x, y, r, w)


def flame(x, y, s=1.0):
    def bez(p0, p1, p2, p3):
        return [tuple((1 - t) ** 3 * p0[k] + 3 * (1 - t) ** 2 * t * p1[k]
                      + 3 * (1 - t) * t * t * p2[k] + t ** 3 * p3[k] for k in (0, 1))
                for t in (i / 12 for i in range(12))]

    pts = (bez((1, -17), (3, -8), (13, -5), (11, 4)) + bez((11, 4), (9, 16), (-9, 16), (-11, 4))
           + bez((-11, 4), (-12, -2), (-9, -6), (-6, -9)) + bez((-6, -9), (-6, -4), (-4, -2), (-2, -2))
           + bez((-2, -2), (-4, -8), (-3, -13), (1, -17)))
    return poly(*[(x + px * s, y + py * s) for px, py in pts])


def snowflake(x, y, r=9, w=3.2):
    out = []
    for i in range(3):
        a = math.radians(60 * i + 90)
        out += line(w, (x - r * math.cos(a), y - r * math.sin(a)),
                    (x + r * math.cos(a), y + r * math.sin(a)))
    return out


def steam(x, y, h=14, w=3.6):
    return curve(w, (x, y), (x + 6, y - h * .3), (x, y - h * .55)) + \
        curve(w, (x, y - h * .55), (x - 6, y - h * .8), (x, y - h))


def heart(x, y, s=1.0):
    return (disc(x - 6.2 * s, y - 3 * s, 7.6 * s)
            + disc(x + 6.2 * s, y - 3 * s, 7.6 * s)
            + poly((x - 13.3 * s, y - .5 * s), (x, y - 4 * s),
                   (x + 13.3 * s, y - .5 * s), (x, y + 14 * s)))


def moon(x, y, r, bite=.78, dx=.5, dy=-.3):
    """A crescent: the disc less a second disc, as one outline."""
    R = r
    r2 = r * bite
    cx, cy = x + dx * r, y + dy * r
    outer = [p for p in _circle(x, y, R, 200) if math.dist(p, (cx, cy)) >= r2]
    inner = [p for p in _circle(cx, cy, r2, 200) if math.dist(p, (x, y)) <= R]
    # Rotate each list so it starts after its gap.
    def unwrap(pts, limit):
        for i in range(len(pts)):
            if math.dist(pts[i], pts[i - 1]) > limit:
                return pts[i:] + pts[:i]
        return pts

    outer = unwrap(outer, R * .1)
    inner = unwrap(inner, r2 * .1)
    if math.dist(outer[-1], inner[0]) > math.dist(outer[-1], inner[-1]):
        inner = inner[::-1]
    return [(outer + inner, False)]
