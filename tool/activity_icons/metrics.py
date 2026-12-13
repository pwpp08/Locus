"""The dashboard and trend cards' line icons, traced from the reference screen.

Every icon sits in the same frame, so their relative sizes hold: the frame is
272 units wide, centred on (192, 192) of a 384-unit cell, and an
`Icon(size: I.lg)` shows it at the reference's size. Unlike the pictograms
they are never re-centred or rescaled.

Coordinates are read off a 1800x1200 sheet of six enlarged cells (600 apart,
1.5 px a unit, first cell at 10,20); `at(col, row)` picks the cell.
"""

import math
import re

from shapes import cap, limb, poly

METRICS = {}
_cell = [10, 20]


def at(col, row):
    _cell[0], _cell[1] = 10 + 600 * col, 20 + 600 * row


def pt(x, y):
    return (((x - _cell[0]) / 1.5 - 192) * 100 / 272 + 50,
            ((y - _cell[1]) / 1.5 - 192) * 100 / 272 + 50)


def ln(v):
    return v / 1.5 * 100 / 272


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


def stroke(w, d):
    out = []
    for p in _paths(d):
        out += limb([pt(*q) for q in p], ln(w) / 2)
    return out


def fill(d):
    out = []
    for p in _paths(d):
        out += poly(*[pt(*q) for q in p])
    return out


def circle(cx, cy, rx, ry, a0=0, a1=360):
    n = max(int(abs(a1 - a0) / 6), 2)
    return [(cx + rx * math.cos(math.radians(a0 + (a1 - a0) * i / n)),
             cy + ry * math.sin(math.radians(a0 + (a1 - a0) * i / n)))
            for i in range(n + 1)]


def arc(w, cx, cy, r, a0=0, a1=360, ry=None):
    """Degrees, 0 to the right, growing clockwise."""
    return limb([pt(*q) for q in circle(cx, cy, r, ry or r, a0, a1)], ln(w) / 2)


def donut(cx, cy, outer, inner, cuts, gap):
    """A thick ring cut by straight gaps of one width at the angles [cuts]."""
    out = []
    ends = cuts[1:] + [cuts[0] + 360]
    for a, b in zip(cuts, ends):
        pts = []
        for r, fwd in ((outer, True), (inner, False)):
            h = math.degrees(math.asin(gap / 2 / r))
            seg = circle(cx, cy, r, r, a + h, b - h)
            pts += seg if fwd else seg[::-1]
        out += poly(*[pt(*q) for q in pts])
    return out


def icon(name, *parts):
    shapes = []
    for p in parts:
        shapes += p
    METRICS[name] = shapes


W = 22

# ── sheet 1 ────────────────────────────────────────────────────────────────
at(0, 0)
icon('mHrv', stroke(23, """M115 290 L232 290 Q246 292 246 306 L248 372 L360 193 Q368 181 380 181
    Q405 182 406 210 L406 290 L480 290 Q498 292 492 306 L474 338 Q469 349 456 349 L372 349
    Q353 347 353 330 L353 278 L247 455 Q237 470 218 470 Q192 470 192 448 L192 349 L110 349
    Q89 347 97 331 L111 302 Q117 290 128 290"""))
at(1, 0)
SLEEP = stroke(21, """M975 122 C1045 160 1087 235 1085 318 C1083 430 992 516 880 516
    C800 516 730 470 696 401 C725 420 765 432 805 430 C915 427 1000 335 1000 228
    C1000 185 990 150 975 122 Z""")
icon('mSleepPerf', SLEEP)
at(2, 0)
icon('mSteps', stroke(W, """M1436 192 Q1420 184 1408 196 L1326 280 Q1306 305 1318 334
    L1446 492 Q1468 529 1502 529 L1640 529 Q1672 527 1672 494 Q1672 460 1642 450 L1568 428
    L1542 340 Q1535 318 1546 300 Q1568 276 1546 266 L1530 262 L1590 198 L1540 176 L1498 131
    L1442 200 Q1428 222 1436 255 Q1446 296 1480 296 L1538 282"""),
     stroke(W, 'M1352 268 Q1340 292 1358 312 L1492 465'))
at(0, 1)
icon('mCalories', stroke(20, """M256 732 C318 746 344 790 340 848 C336 890 296 916 298 950
    C300 975 318 988 338 987 C366 985 384 962 379 930 L356 893 C394 915 412 950 412 990
    C412 1055 358 1108 292 1108 C226 1108 172 1055 172 990 C172 950 190 926 214 900 L272 836
    C292 812 302 792 294 772 C286 752 272 740 256 732 Z"""))
at(1, 1)
GAUGE = (arc(W, 892, 957, 157, 146, 303) + arc(W, 892, 957, 157, 336, 394)
         + fill('M952 902 L1029 820 L1053 844 L960 909 Z'))
icon('mStress', GAUGE)
at(2, 1)


def strain(dy=0):
    return (fill(f'M1295 {808 + dy} L1319 {808 + dy} L1319 {912 + dy} L1295 {912 + dy} Z')
            + fill(f'M1329 {796 + dy} L1353 {796 + dy} L1353 {925 + dy} L1329 {925 + dy} Z')
            + fill(f'M1630 {796 + dy} L1654 {796 + dy} L1654 {925 + dy} L1630 {925 + dy} Z')
            + fill(f'M1664 {808 + dy} L1688 {808 + dy} L1688 {912 + dy} L1664 {912 + dy} Z')
            + stroke(22, f'M1290 {860 + dy} L1296 {860 + dy}')
            + stroke(22, f'M1688 {860 + dy} L1694 {860 + dy}')
            + stroke(W, f"""M1352 {860 + dy} Q1372 {856 + dy} 1376 {872 + dy} L1442 {1092 + dy}
                Q1448 {1108 + dy} 1462 {1108 + dy} L1528 {1108 + dy} Q1544 {1108 + dy} 1550 {1092 + dy}
                L1610 {872 + dy} Q1614 {856 + dy} 1632 {860 + dy}""")
            + stroke(21, f"""M1405 {862 + dy} L1580 {862 + dy} L1526 {988 + dy}
                Q1492 {1040 + dy} 1458 {988 + dy} Z""")
            + arc(20, 1492, 968 + dy, 29, ry=36))


icon('mStrain', strain())
icon('mStrainRecovery', strain())

# ── sheet 2 ────────────────────────────────────────────────────────────────
at(0, 0)
icon('mAvgHr', stroke(19, """M291 232 L250 189 Q232 166 209 166 Q188 166 170 181 L124 228
    Q108 246 108 269 Q108 292 123 310 L270 467 Q280 480 291 480 Q303 480 313 467 L461 310
    Q476 292 476 269 Q476 246 460 228 L414 181 Q396 166 375 166 Q352 166 334 189 Z"""))
at(1, 0)


def crescent_c(x, y):
    """The C-shaped double moon, its outer circle centred on (x, y)."""
    def p(dx, dy):
        return f'{x + dx} {y + dy}'

    return (stroke(20, f"M{p(163, -65)} C{p(133, -132)} {p(68, -170)} {p(0, -170)} "
                       f"C{p(-94, -170)} {p(-170, -94)} {p(-170, 0)} "
                       f"C{p(-170, 95)} {p(-94, 172)} {p(0, 172)} "
                       f"C{p(70, 172)} {p(133, 130)} {p(163, 63)}")
            + stroke(20, f"M{p(163, -65)} C{p(138, -97)} {p(100, -115)} {p(58, -115)} "
                         f"C{p(-7, -115)} {p(-60, -63)} {p(-60, 0)} "
                         f"C{p(-60, 65)} {p(-7, 115)} {p(58, 115)} "
                         f"C{p(103, 115)} {p(137, 95)} {p(163, 63)}")
            + stroke(12, f'M{p(48, -128)} Q{p(78, -128)} {p(96, -116)}')
            + stroke(12, f'M{p(48, 128)} Q{p(78, 128)} {p(96, 116)}'))


icon('mHoursSlept', crescent_c(893, 333), stroke(14, 'M951 252 L955 339 L995 382'))
at(2, 0)
icon('mRestingHr', stroke(W, """M1433 263 L1410 237 Q1392 214 1369 214 Q1348 214 1331 229
    L1310 250 Q1295 265 1295 283 Q1295 301 1310 318 L1415 425 Q1424 436 1433 436
    Q1444 436 1453 425 L1503 375"""),
     stroke(W, """M1433 263 L1457 237 Q1473 214 1495 214 Q1516 214 1532 229 L1561 258
    Q1574 272 1575 286 Q1575 302 1565 315"""),
     stroke(26, 'M1616 256 L1616 425'), stroke(W, 'M1541 348 L1616 426 L1691 348'))
at(0, 1)


def lungs(mirror, d):
    """Path [d] and its mirror image about x = [mirror]."""
    flipped = re.sub(r'(-?\d+) (-?\d+)', lambda m: f'{2 * mirror - int(m.group(1))} {m.group(2)}', d)
    return stroke(W, d) + stroke(W, flipped)


icon('mVo2max',
     lungs(292, """M250 910 C264 892 264 864 246 850 C232 836 204 834 188 850 L114 965
     C102 985 99 1005 104 1030 C112 1064 140 1072 170 1072 L218 1072 C246 1072 260 1055 260 1028
     L260 975"""),
     stroke(W, 'M292 776 L292 915'), stroke(W, 'M261 806 L292 776 L323 806'),
     lungs(292, 'M292 915 L180 1014'), lungs(292, 'M170 976 L170 1018 L212 1018'))
at(1, 1)
icon('mRecovery',
     arc(W, 893, 775, 30, ry=40),
     stroke(18, 'M874 808 L868 832'), stroke(18, 'M912 808 L918 832'),
     lungs(892, 'M892 844 L838 844 Q824 844 816 856 L768 922 L694 922'),
     lungs(892, 'M694 922 L694 950 Q698 962 716 965 L780 977 L800 975 L836 916 L852 966 L852 1004 L892 1032'),
     stroke(20, 'M866 1035 L808 990 Q792 977 776 990 Q757 1009 776 1029 L842 1071'),
     stroke(20, """M978 995 Q997 979 1013 994 Q1026 1012 1007 1027 L915 1097 Q903 1106 887 1106
     L809 1106 Q793 1104 794 1090 Q796 1076 815 1075 L879 1068 Z"""),
     stroke(20, 'M945 1063 L978 1068 Q998 1074 997 1089 Q995 1103 975 1103 L892 1103'))
# ── sheet 3 ────────────────────────────────────────────────────────────────
at(0, 0)
icon('mTimeInBed', arc(W, 293, 363, 161), arc(20, 290, 172, 27), arc(20, 290, 358, 27),
     cap(pt(309, 338), pt(377, 271), ln(17) / 2, ln(11) / 2), stroke(25, 'M413 188 L462 236'))
at(1, 0)
icon('mWeight',
     stroke(26, """M770 150 L1014 150 Q1062 150 1062 198 L1062 444 Q1062 492 1014 492 L770 492
     Q722 492 722 444 L722 198 Q722 150 770 150 Z"""),
     arc(W, 892, 308, 107, 180, 360), stroke(W, 'M786 308 L998 308'),
     fill('M883 300 L889 244 L896 244 L902 300 Z'),
     stroke(13, 'M815 273 L830 279'), stroke(13, 'M844 236 L855 248'), stroke(13, 'M892 206 L892 224'),
     stroke(13, 'M940 236 L929 248'), stroke(13, 'M969 273 L954 279'))
at(2, 0)
icon('mRespRate',
     lungs(1492, """M1448 295 C1462 280 1464 256 1446 238 C1430 224 1404 218 1388 236 L1316 352
     C1302 374 1300 398 1310 424 C1322 455 1348 462 1376 462 L1414 462 C1442 462 1456 448 1456 420
     L1456 355"""),
     stroke(20, 'M1492 180 L1492 298'), lungs(1492, 'M1492 298 L1402 376'),
     lungs(1492, 'M1403 317 L1428 343'))
at(0, 1)
MOON_DOT = fill("""M320 872 C338 884 347 903 346 925 C345 955 320 981 290 981 C268 981 250 969 237 949
    C250 957 265 961 278 958 C306 951 323 929 323 903 C324 889 323 880 320 872 Z""")
REST = donut(292, 925, 184, 123, [0, 90, 225, 270], 23) + MOON_DOT
icon('mRestorativePct', REST)
icon('mRestorativeHours', REST)
at(1, 1)
icon('mConsistency',
     stroke(W, 'M862 764 C782 768 723 835 723 913 C723 992 782 1062 862 1068'),
     stroke(W, 'M936 762 C858 766 801 833 801 913 C801 995 862 1062 940 1067'),
     stroke(W, 'M862 764 C890 756 915 760 936 762'), stroke(W, 'M862 1068 C892 1072 915 1070 940 1067'),
     stroke(W, 'M936 762 C998 762 1050 800 1077 862'), stroke(W, 'M940 1067 C1004 1066 1052 1030 1077 972'),
     stroke(W, """M1077 862 C1054 835 1026 816 990 816 C935 816 893 860 893 915 C893 970 935 1014 990 1014
     C1028 1014 1056 998 1077 972"""),
     stroke(12, 'M880 789 Q960 780 1004 801'), stroke(12, 'M880 1041 Q960 1050 1004 1029'))
at(2, 1)
icon('mSleepDebt', crescent_c(1492, 927), stroke(W, 'M1510 932 L1592 932'))

# ── sheet 4 ────────────────────────────────────────────────────────────────
at(0, 0)


def bar(x0, x1, top):
    return stroke(25, f"""M{x0} 355 L{x0} {top + 15} Q{x0} {top} {x0 + 15} {top} L{x1 - 15} {top}
        Q{x1} {top} {x1} {top + 15} L{x1} 355""")


icon('mEfficiency', bar(122, 176, 297), bar(217, 271, 244), bar(313, 366, 149), bar(408, 462, 204),
     stroke(22, 'M119 406 Q128 410 128 425 L128 490 Q128 510 116 514'),
     stroke(W, 'M126 465 L438 465 Q462 468 462 492 L462 512'),
     stroke(18, 'M160 456 L160 440 Q164 420 188 420 Q214 422 220 438'),
     stroke(20, 'M234 454 L234 430 Q238 408 264 408 L372 415 Q432 424 440 454'))
at(1, 0)
icon('mHoursPct',
     fill("""M908 135 C800 138 710 224 710 332 C710 445 798 529 904 529 C962 529 1012 506 1047 466
     L1003 437 C976 462 940 477 904 477 C822 477 759 412 759 332 C759 251 825 190 908 187 Z"""),
     fill("""M1043 252 L1063 236 C1080 264 1090 297 1090 332 C1090 368 1080 401 1062 430 L1042 414
     C1057 389 1065 360 1065 332 C1065 303 1058 276 1043 252 Z"""),
     fill("""M1002 148 C1020 161 1028 180 1026 201 C1023 228 1000 247 975 247 C954 247 940 236 929 219
     C945 228 961 229 975 224 C996 217 1008 200 1008 180 C1008 168 1006 157 1002 148 Z"""),
     fill('M906 231 L914 231 L922 333 L982 414 L974 420 L899 346 Z'))
at(2, 0)
icon('mZonesAll',
     stroke(W, """M1492 242 L1452 198 Q1434 170 1411 170 Q1388 170 1370 186 L1323 236
     Q1307 254 1307 275 Q1307 298 1323 318 L1468 473 Q1480 486 1492 486 Q1506 486 1520 470"""),
     stroke(W, """M1492 242 L1532 198 Q1550 170 1573 170 Q1595 170 1613 186 L1660 235
     Q1676 253 1676 275 Q1676 293 1668 310"""),
     arc(19, 1593, 387, 68), stroke(9, 'M1592 341 L1594 390 L1620 415'))
at(0, 1)
HEART_Z = """M291 835 L250 791 Q232 766 209 766 Q188 766 170 781 L123 830 Q108 847 108 868
    Q108 891 123 909 L270 1066 Q280 1080 291 1080 Q303 1080 313 1066 L461 909 Q475 891 475 868
    Q475 847 460 830 L414 781 Q396 766 375 766 Q352 766 334 791 Z"""
icon('mZones13', stroke(23, HEART_Z), fill('M178 908 L407 908 L387 933 L196 933 Z'),
     fill('M226 960 L358 960 L337 985 L247 985 Z'), fill('M273 1010 L311 1010 L292 1029 Z'))
at(1, 1)
icon('mZones45',
     stroke(23, re.sub(r'(-?\d+) (-?\d+)', lambda m: f'{int(m.group(1)) + 600} {int(m.group(2)) - 5}', HEART_Z)),
     fill('M780 823 L800 798 Q808 791 816 798 L838 823 Z'),
     fill('M946 823 L968 798 Q975 791 983 798 L1003 823 Z'),
     fill('M748 848 L866 848 Q892 878 918 848 L1036 848 L1036 875 L748 875 Z'))
at(2, 1)
icon('mLeanMass',
     stroke(W, """M1478 800 L1478 946 L1580 1046 C1550 1075 1515 1090 1470 1090
     C1392 1090 1334 1022 1334 940 C1334 866 1396 800 1478 800 Z"""),
     stroke(W, 'M1516 766 C1590 770 1655 832 1656 905 L1516 905 Z'),
     stroke(20, 'M1532 941 L1644 941 C1642 970 1630 1000 1610 1019 Z'))

# ── sheet 5 ────────────────────────────────────────────────────────────────
at(1, 0)


def plate(x0, x1, y0, y1):
    return stroke(W, f"""M{x0} {y0 + 16} Q{x0} {y0} {x0 + 16} {y0} L{x1 - 14} {y0} Q{x1} {y0} {x1} {y0 + 16}
        L{x1} {y1 - 16} Q{x1} {y1} {x1 - 14} {y1} L{x0 + 16} {y1} Q{x0} {y1} {x0} {y1 - 16} Z""")


icon('mStrengthTime', plate(707, 745, 235, 419), plate(755, 801, 207, 446), plate(983, 1029, 207, 446),
     plate(1039, 1077, 235, 419), stroke(32, 'M801 326 L983 326'), stroke(26, 'M695 326 L707 326'),
     stroke(26, 'M1077 326 L1089 326'))

# ── not on the reference screen: the same pieces, recombined ───────────────


def small_gauge(x, y):
    """The stress dial at corner size, its line as heavy as every other."""
    return (arc(W, x, y, 88, 146, 303) + arc(W, x, y, 88, 336, 394)
            + fill(f'M{x + 30} {y - 36} L{x + 72} {y - 82} L{x + 90} {y - 64} L{x + 40} {y - 26} Z'))


at(0, 0)
icon('mSleepStress',
     stroke(21, """M214 228 C262 254 289 303 288 358 C286 431 228 488 154 488 C101 488 55 458 32 413
     C48 425 75 433 101 434 C174 432 230 370 230 298 C230 265 224 244 214 228 Z"""),
     small_gauge(392, 214))
icon('mNonActivityStress',
     arc(W, 186, 242, 38, ry=44),
     stroke(W, 'M108 488 L108 372 Q108 326 154 326 L218 326 Q264 326 264 372 L264 488'),
     stroke(W, 'M186 412 L186 488'), small_gauge(392, 214))
at(0, 0)
icon('mVolume', stroke(W, 'M140 220 L444 220 L482 470 L102 470 Z'), arc(W, 292, 168, 52))
icon('mSkinTemp', stroke(W, 'M250 370 L250 140 Q250 100 292 100 Q334 100 334 140 L334 370'),
     arc(W, 292, 420, 72, -55, 235), arc(30, 292, 420, 22), stroke(24, 'M292 250 L292 420'))
icon('mAging', stroke(W, 'M170 100 L414 100'), stroke(W, 'M170 480 L414 480'),
     stroke(W, 'M192 110 L192 160 C192 220 292 250 292 290 C292 330 192 360 192 420 L192 470'),
     stroke(W, 'M392 110 L392 160 C392 220 292 250 292 290 C292 330 392 360 392 420 L392 470'))
icon('mCompare', stroke(W, 'M110 420 L210 270 L310 340 L470 150'),
     stroke(16, 'M110 210 L250 390 L350 250 L470 420'), arc(26, 470, 150, 14), arc(22, 470, 420, 12))
