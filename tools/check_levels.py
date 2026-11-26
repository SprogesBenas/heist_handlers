#!/usr/bin/env python3
"""Solvability check for the Heist Handlers level files.
Usage:  python tools/check_levels.py            (checks every levels/level_*.gd in the project)
Run it from the project folder (the one with project.godot)."""
import re, sys, glob, math
from collections import deque

def parse(path):
    t = open(path, encoding='utf-8').read()
    d = {}
    d['name'] = re.search(r'const NAME := "([^"]+)"', t).group(1)
    d['time'] = float(re.search(r'const TIME_LIMIT := ([\d.]+)', t).group(1))
    m = re.search(r'const MAP := \[(.*?)\n\]', t, re.S)
    d['map'] = re.findall(r'"([^"]+)"', m.group(1))
    d['cams'] = re.findall(r'"([NESW])"', re.search(r'const CAM_FACING := \[(.*?)\]', t).group(1))
    hs = re.search(r'const HIDING_SPOTS := \[(.*?)\n\]', t, re.S).group(1)
    d['hide'] = [(int(a), int(b)) for a, b in re.findall(r'Vector2i\((\d+), (\d+)\)', hs)]
    gw = re.search(r'const GUARD_WAYPOINTS := \[(.*?)\n\]', t, re.S).group(1)
    d['guard'] = [(int(a), int(b)) for a, b in re.findall(r'Vector2i\((\d+), (\d+)\)', gw)]
    d['props'] = []
    pm = re.search(r'const PROPS := \[(.*?)\n\]', t, re.S)
    if pm:
        for m in re.finditer(r'\{"type": "(\w+)", "cell": Vector2i\((\d+), (\d+)\), "wall": "([NESW])"(?:, "along": (-?[\d.]+))?\}', pm.group(1)):
            d['props'].append({'type': m.group(1), 'cell': (int(m.group(2)), int(m.group(3))), 'wall': m.group(4), 'along': float(m.group(5) or 0)})
    d['doors'] = {}
    for m in re.finditer(r'Vector2i\((\d+), (\d+)\): \{"room": "([^"]+)".*?"dir": Vector3\((-?\d+), 0, (-?\d+)\)(?:, "locked": (true|false))?', t):
        d['doors'][(int(m.group(1)), int(m.group(2)))] = (m.group(3), (int(m.group(4)), int(m.group(5))), m.group(6) != 'false')
    return d

N4 = [(1, 0), (-1, 0), (0, 1), (0, -1)]
def walk(g, c, boxes=()):
    x, y = c
    return 0 <= y < len(g) and 0 <= x < len(g[y]) and g[y][x] != '#' and c not in boxes
def bfs(g, s, boxes=(), blocked=()):
    seen = {s: None}; q = deque([s])
    while q:
        cur = q.popleft()
        for dx, dy in N4:
            n = (cur[0] + dx, cur[1] + dy)
            if n in seen or not walk(g, n, boxes) or n in blocked: continue
            seen[n] = cur; q.append(n)
    return seen
def path(g, s, t, boxes=()):
    seen = bfs(g, s, boxes)
    if t not in seen: return None
    p = []; c = t
    while c is not None: p.append(c); c = seen[c]
    return p[::-1]
def find(g, ch): return [(x, y) for y, r in enumerate(g) for x, v in enumerate(r) if v == ch]

FACE = {'E': (1, 0), 'W': (-1, 0), 'S': (0, 1), 'N': (0, -1)}
def los(g, a, b):
    ax, ay, bx, by = a[0] + .5, a[1] + .5, b[0] + .5, b[1] + .5
    n = int(max(abs(bx - ax), abs(by - ay)) * 8) + 1
    for i in range(1, n):
        x = ax + (bx - ax) * i / n; y = ay + (by - ay) * i / n
        if g[int(y)][int(x)] in '#D': return False
    return True
def sees(g, cam, f, cell):
    dx, dy = cell[0] - cam[0], cell[1] - cam[1]
    d = math.hypot(dx, dy)
    if d < 0.5 or d * 2 >= 40: return False
    if (dx * f[0] + dy * f[1]) / d < 0.77: return False
    return los(g, cam, cell)

# ---------- props (furniture): sizes in metres, must match TYPES in scripts/props.gd ----------
# type: (width along the wall, depth out from the wall)
PROP_SIZE = {'wardrobe': (1.15, 0.55), 'water_dispenser': (0.54, 0.54), 'mop': (0.6, 0.23), 'water_bucket': (0.4, 0.42), 'trash_bin': (0.45, 0.45)}
WALL_STEP = {'N': (0, -1), 'S': (0, 1), 'E': (1, 0), 'W': (-1, 0)}
CELL_M = 2.0

def prop_rect(p):
    """The floor area of a prop as (x0, z0, x1, z1) in metres."""
    w, dp = PROP_SIZE[p['type']]
    cx, cz = (p['cell'][0] + .5) * CELL_M, (p['cell'][1] + .5) * CELL_M
    sx, sz = WALL_STEP[p['wall']]
    off = CELL_M / 2 - dp / 2 - 0.02
    px, pz = cx + sx * off, cz + sz * off
    if p['wall'] in 'NS': px += p['along']; hx, hz = w / 2, dp / 2
    else: pz += p['along']; hx, hz = dp / 2, w / 2
    return (px - hx, pz - hz, px + hx, pz + hz)

def check_props(d, guard_cells, errs, info):
    g = d['map']; H = len(g); W = len(g[0])
    P = find(g, 'P'); E = find(g, 'E'); T = find(g, 'T')
    dcells = find(g, 'D')
    special = set(dcells) | set(P) | set(E) | set(T) | set(d['hide'])
    for ch in '12345678': special |= set(find(g, ch))
    near_door = {(x + dx, y + dy) for (x, y) in dcells for dx in range(-2, 3) for dy in range(-2, 3)}
    near_spawn = {(x + dx, y + dy) for (x, y) in P + E + T for dx in (-1, 0, 1) for dy in (-1, 0, 1)}
    rects = []
    for p in d['props']:
        name = '%s at %s (%s wall)' % (p['type'], p['cell'], p['wall'])
        if p['type'] not in PROP_SIZE: errs.append('%s: unknown prop type' % name); continue
        c = p['cell']
        if not (0 <= c[1] < H and 0 <= c[0] < W) or g[c[1]][c[0]] == '#': errs.append('%s: not on a floor cell' % name); continue
        sx, sy = WALL_STEP[p['wall']]
        if g[c[1] + sy][c[0] + sx] != '#': errs.append('%s: that side of the cell is not a wall, the prop would float in the room' % name)
        opp = (c[0] - sx, c[1] - sy)
        if g[opp[1]][opp[0]] == '#': errs.append('%s: walls on both sides of the cell, it is a narrow corridor' % name)
        if c in special: errs.append('%s: that cell is a door, start, target, camera, elevator or hiding box' % name)
        if c in near_door: errs.append('%s: too close to a door (keypad and plaque are there, and the door swings)' % name)
        if c in near_spawn: errs.append('%s: too close to the start, an elevator or the target' % name)
        if c in guard_cells: errs.append('%s: on the guard\'s route' % name)
        w = PROP_SIZE[p['type']][0]
        if abs(p['along']) > CELL_M / 2 - w / 2 - 0.02 + 1e-9: errs.append('%s: "along" %.2f pushes it out of its cell (max %.2f)' % (name, p['along'], CELL_M / 2 - w / 2 - 0.02))
        r = prop_rect(p)
        for (q, qn) in rects:
            if r[0] < q[2] + .08 and q[0] < r[2] + .08 and r[1] < q[3] + .08 and q[1] < r[3] + .08:
                errs.append('%s overlaps (or nearly touches) %s' % (name, qn))
        rects.append((r, name))
    kinds = {}
    for p in d['props']: kinds[p['type']] = kinds.get(p['type'], 0) + 1
    if d['props']: info.append('props: ' + ', '.join('%d %s' % (n, k) for k, n in sorted(kinds.items())))

def check(d, verbose=True):
    g = d['map']; errs = []; info = []
    W = len(g[0]); H = len(g)
    if any(len(r) != W for r in g): errs.append('rows differ in length')
    if any(g[0][x] != '#' or g[-1][x] != '#' for x in range(W)) or any(r[0] != '#' or r[-1] != '#' for r in g): errs.append('border is not all wall')
    P = find(g, 'P'); T = find(g, 'T'); E = find(g, 'E')
    if len(P) != 1 or len(T) != 1: errs.append('need exactly one P and one T'); return errs, info
    P, T = P[0], T[0]
    # doors
    dcells = find(g, 'D')
    if set(dcells) != set(d['doors']): errs.append('DOORS entries do not match the D cells in the map')
    for (x, y) in dcells:
        ew = g[y][x-1] == '#' and g[y][x+1] == '#' and g[y-1][x] != '#' and g[y+1][x] != '#'
        ns = g[y-1][x] == '#' and g[y+1][x] == '#' and g[y][x-1] != '#' and g[y][x+1] != '#'
        if not (ew or ns): errs.append('door %s is not in a wall gap' % ((x, y),))
        if (x, y) in d['doors']:
            dv = d['doors'][(x, y)][1]
            if not walk(g, (x + dv[0], y + dv[1])) or not walk(g, (x - dv[0], y - dv[1])): errs.append('door %s dir is wrong' % ((x, y),))
    # reach
    reach = bfs(g, P)
    for name, c in [('T', T)] + [('door %s' % (c,), c) for c in dcells] + [('cam %d' % (i + 1), c) for i, c in enumerate([find(g, str(i + 1))[0] for i in range(len(d['cams']))])] + [('guard %s' % (c,), c) for c in d['guard']] + [('fake %s' % (c,), c) for c in E]:
        if c not in reach: errs.append('%s not reachable from the start' % name)
    # hall = start component with doors removed
    hall = bfs([r.replace('D', '#') for r in g], P)
    ncam = len(d['cams'])
    cams = [find(g, str(i + 1)) for i in range(8)]
    if sum(1 for c in cams if c) != ncam: errs.append('camera digits and CAM_FACING disagree')
    cams = [c[0] for c in cams if c]
    if ncam > 6: errs.append('more than 6 cameras')
    if not d['guard']: errs.append('no guard route')
    # each door: room behind it must contain something (not a closet) and be reachable only through the door
    for c in dcells:
        if c in hall: errs.append('door %s inside hall region' % (c,))
    # cameras
    covered = set()
    for i, (c, f) in enumerate(zip(cams, d['cams'])):
        if c not in hall: errs.append('camera %d is not in a hallway' % (i + 1))
        vis = [h for h in hall if sees(g, c, FACE[f], h)]
        covered |= set(vis)
        info.append('cam%d sees %d hallway cells' % (i + 1, len(vis)))
        if len(vis) < 10: errs.append('camera %d sees only %d hallway cells' % (i + 1, len(vis)))
        if sees(g, c, FACE[f], P): errs.append('camera %d can see the start elevator (alarm at second 0)' % (i + 1))
    # hiding boxes
    boxes = set(d['hide'])
    for b in boxes:
        if g[b[1]][b[0]] not in '.l': errs.append('hiding box %s is not on plain floor' % (b,))
        if any((b[0] + dx, b[1] + dy) in dcells for dx in (-1, 0, 1) for dy in (-1, 0, 1)): errs.append('hiding box %s touches a door' % (b,))
        if b in d['guard']: errs.append('hiding box %s on a guard waypoint' % (b,))
    r2 = bfs(g, P, boxes)
    for name, c in [('T', T)] + [('door %s' % (c,), c) for c in dcells] + [('waypoint %s' % (c,), c) for c in d['guard']]:
        if c not in r2: errs.append('%s unreachable once the boxes are placed' % name)
    # guard loop
    L = 0; wp = d['guard']
    for i in range(len(wp)):
        p = path(g, wp[i], wp[(i + 1) % len(wp)], boxes)
        if p is None: errs.append('guard cannot walk %s -> %s' % (wp[i], wp[(i + 1) % len(wp)])); break
        L += len(p) - 1
    # route P -> T
    pr = path(g, P, T, boxes)
    doors_on = [c for c in pr if c in d['doors']] if pr else []
    locked = [c for c in doors_on if d['doors'][c][2]]
    nlocked = sum(1 for v in d['doors'].values() if v[2])
    # look-alike score: wall pattern around P vs each fake, seen from the way each one faces
    def facing(c):
        for k, (dx, dy) in FACE.items():
            if walk(g, (c[0] + dx, c[1] + dy)): return (dx, dy)
    def window(c, r=3):
        f = facing(c); right = (-f[1], f[0]); out = []
        for a in range(0, 2 * r + 1):
            for b in range(-r, r + 1):
                x, y = c[0] + f[0] * a + right[0] * b, c[1] + f[1] * a + right[1] * b
                out.append('#' if not (0 <= y < H and 0 <= x < W) else ('#' if g[y][x] == '#' else ('D' if g[y][x] == 'D' else '.')))
        return out
    wp_ = window(P)
    sims = []
    for e in E:
        w = window(e); sims.append(sum(1 for a, b in zip(wp_, w) if a == b) / len(w))
    gcells = set()
    for i in range(len(wp)):
        pp = path(g, wp[i], wp[(i + 1) % len(wp)], boxes)
        gcells.add(wp[i]); gcells.update(pp or [])
    check_props(d, gcells, errs, info)
    info.insert(0, '%dx%d cells, %d doors (%d locked), %d cameras, %d fake elevators, %d hiding boxes' % (W, H, len(dcells), nlocked, ncam, len(E), len(boxes)))
    info.append('start->target: %d cells (~%d s walking), passes %d doors (%d locked), time limit %d s' % (len(pr) - 1, (len(pr) - 1) * 2 / 4.0, len(doors_on), len(locked), d['time']))
    info.append('guard loop: ~%d cells, ~%d s per lap' % (L, L * 2 / 1.8))
    info.append('hallway coverage by cameras: %d%% of hallway cells' % (100 * len(covered) // max(1, len(hall))))
    if sims: info.append('fake elevators: start-area wall pattern matches the real start by ' + ', '.join('%d%%' % (s * 100) for s in sims))
    return errs, info

if __name__ == '__main__':
    files = sys.argv[1:] or sorted(glob.glob('levels/level_*.gd'))
    bad = 0
    for f in files:
        d = parse(f)
        errs, info = check(d)
        print('== %s (%s)' % (f, d['name']))
        for i in info: print('   ' + i)
        for e in errs: print('   PROBLEM: ' + e)
        bad += len(errs)
    print('ALL OK' if not bad else '%d PROBLEM(S)' % bad)
    sys.exit(1 if bad else 0)