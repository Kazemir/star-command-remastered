"""Compare port routes with the CD planner 0x20622 on all campaign maps.

First dump the port side:
  godot --headless --path game --script res://tests/route_dump.gd -- /tmp/routes.json
Then: python tools/compare_routes.py /tmp/routes.json [game/tests/cd_routes.txt]
"""
import collections
import json
import pathlib
import statistics
import struct
import sys
from concurrent.futures import ProcessPoolExecutor

W, H = 160, 120
PROBE = pathlib.Path(__file__).with_name('probe_combat.py')
cd = None


def load_cd():
    """Reuse the emulator set up by probe_combat.py, without its later checks."""
    global cd
    source = PROBE.read_text()
    source = source[:source.index('assert explorer_path((29,15)')]
    cd = {'__file__': str(PROBE), '__name__': 'probe'}
    exec(compile(source, str(PROBE), 'exec'), cd)


def plan(start, goal):
    ship, put, get = cd['ship'], cd['put'], cd['get']
    cd['cpu'].mem_write(ship, bytes(0x230))
    put(ship+0x14, 14)
    put(ship+0x2c, *start, *goal, *goal, -1, -1)
    put(cd['stack'], 0x320000)
    cd['run'](0x20622, 0x320000, limit=20000000, eax=cd['planner'])
    count = max(0, min(get(ship+0xf8), 50))
    return list(struct.iter_unpack('BB', cd['cpu'].mem_read(ship+0xfc, count*2)))


def step(a, b):
    return tuple(p+(q > p)-(q < p) for p, q in zip(a, b))


def fly(solid, start, goal):
    """Follow the plan, and plan again where a partial route ends."""
    def free(a, b):
        return 0 <= a < W-1 and 1 <= b < H and not any(
            solid[y*W+x] for x in (a, a+1) for y in (b, b-1))
    cells = [start]
    while cells[-1] != goal:
        before = len(cells)
        for point in plan(cells[-1], goal):
            while cells[-1] != point:
                cell = step(cells[-1], point)
                if not free(*cell):
                    return 'blocked', cells
                cells.append(cell)
        if len(cells) == before or len(cells) > 2000:
            return 'gave up', cells
    return 'arrived', cells


def compare(item):
    number, data = item
    if cd is None:
        load_cd()
    solid = data['solid']
    grid = bytearray(W*H)
    for y in range(H):
        for x in range(W):
            grid[x*H+y] = solid[y*W+x]
    cd['cpu'].mem_write(cd['occupancy'], bytes(grid))
    rows = []
    for row in data['pairs']:
        start, goal = tuple(row[:2]), tuple(row[2:4])
        state, cells = fly(solid, start, goal)
        rows.append((number, state, start, goal, cells, [[tuple(c) for c in p] for p in row[4:]]))
    return rows


def gap(a, b):
    return max(min(max(abs(p[0]-q[0]), abs(p[1]-q[1])) for q in b) for p in a)


def arrival(cells, goal):
    for i, (x, y) in enumerate(cells):
        if 0 <= goal[0]-x <= 1 and 0 <= y-goal[1] <= 1:
            return cells[:i+1]
    return cells


def direct(start, goal):
    cells = [start]
    while cells[-1] != goal:
        cells.append(step(cells[-1], goal))
    return cells


if __name__ == '__main__':
    maps = json.loads(pathlib.Path(sys.argv[1]).read_text())
    with ProcessPoolExecutor(6) as pool:
        rows = [r for part in pool.map(compare, maps.items()) for r in part]
    print(f'{len(rows)} routes on {len(maps)} maps', dict(collections.Counter(r[1] for r in rows)))
    for low, high in ((0, 40), (40, 80), (80, 160)):
        part = [r for r in rows if low <= max(abs(a-b) for a, b in zip(r[2], r[3])) < high]
        lost = sum(r[1] != 'arrived' for r in part)
        print(f'  {low}..{high-1} cells: {lost} of {len(part)} fail on CD ({100*lost/len(part):.0f}%)')
    # The transcription has to agree on failures too. CD stops when the hull
    # covers the goal tile, so drop the cells after that.
    wrong = [r for r in rows if arrival(r[4], r[3]) != r[5][2]]
    print(f'planner.gd: {len(rows)-len(wrong)} of {len(rows)} routes identical to CD')
    for r in wrong[:5]:
        print('  differs', r[0], r[2], r[3], r[1], len(r[4]), len(r[5][2]))
    if len(sys.argv) > 2:
        # Fixture for orders_test.gd: map, start, goal, then the CD corners.
        lines = []
        for number in list(maps)[::4]:
            part = [r for r in rows if r[0] == number and r[4] != direct(r[2], r[3])]
            lost = [r for r in part if r[1] != 'arrived']
            for r in lost[:3]+[r for r in part if r[1] == 'arrived'][:5]:
                cells = arrival(r[4], r[3])
                corners = [c for i, c in enumerate(cells) if i in (0, len(cells)-1) or
                           (c[0]*2, c[1]*2) != (cells[i-1][0]+cells[i+1][0], cells[i-1][1]+cells[i+1][1])]
                lines.append(' '.join(map(str, [number, *r[2], *r[3], *sum(corners, ())])))
        pathlib.Path(sys.argv[2]).write_text('\n'.join(lines)+'\n')
    bent = [r for r in rows if r[1] == 'arrived' and r[4] != direct(r[2], r[3])]
    print(f'{len(bent)} completed routes with obstacles')
    for k, name in enumerate(('player click', 'player attack')):
        gaps = [max(gap(r[4], r[5][k]), gap(r[5][k], r[4])) for r in bent]
        same = sum(r[4] == r[5][k] for r in bent)
        ratio = sorted((len(r[4])-1)/(len(r[5][k])-1) for r in bent)
        print(f'  {name}: identical {100*same/len(bent):.0f}%, within 3 cells '
              f'{100*sum(g <= 3 for g in gaps)/len(bent):.0f}%, over 10 cells apart '
              f'{100*sum(g > 10 for g in gaps)/len(bent):.0f}%, CD length median '
              f'{statistics.median(ratio):.2f} p90 {ratio[int(.9*len(ratio))]:.2f} max {ratio[-1]:.2f}')
