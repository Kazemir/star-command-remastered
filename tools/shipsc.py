"""Decode the CD campaign variants of the fourth player sprite bank."""

HEADS = [0, 1, 2, 3, 4, 5, 13, 14, 15, 16, 66]
BLOCK = 23 * 23


def sprite_parts():
    # Block intervals, in units of 23x23 bytes. Only slots changed by SHIPSC.
    for race, start in enumerate((0, 310, 588, 866)):
        for slot in range(6):
            yield race*11 + slot, start + slot*36, 36
        for slot in range(2):
            yield race*11 + 9 + slot, 292 + race*278 + slot*9, 9
    for i, kind in enumerate(HEADS):
        yield kind, 1144 + i*18, 18
    for i in range(4):
        yield 50+i, 1342 + i*20, 20
    for i, start in enumerate((1422, 1438, 1444, 1450)):
        yield 54+i, start, 16 if i == 0 else 6


def changed_slots(raw, base):
    assert len(raw) == len(base)
    changed = {i//BLOCK for i in range(0, len(raw), BLOCK)
               if raw[i:i+BLOCK] != base[i:i+BLOCK]}
    parts = {}
    for kind, start, size in sprite_parts():
        interval = range(start, start+size)
        if changed.intersection(interval):
            parts.setdefault(kind, []).append(start)
            changed.difference_update(interval)
    if changed:
        raise ValueError(f'Unidentified blocks: {sorted(changed)}')
    return parts


def rows(raw, block, width, height, reverse=False):
    start = block * BLOCK
    result = []
    for y in reversed(range(height)):
        row = raw[start + width*y:start + width*(y+1)]
        result.append(row[::-1] if reverse else row)
    return result


def hull_frame(raw, kind, start, direction):
    if kind >= 54:
        half = rows(raw, start + 2*direction, 23, 46)
        return [r + r[::-1] for r in half]
    frame = min(direction, 16-direction)
    if kind >= 50:
        # Only the upper half rotates. The pedestal is always frame nine.
        return rows(raw, start + 2*frame, 46, 23, direction > 8) + rows(raw, start+18, 46, 23)
    size = 23 if kind % 11 >= 9 else 46
    return rows(raw, start + frame*(size*size//BLOCK), size, size, direction > 8)


def head_frame(raw, kind, direction):
    start = 1144 + HEADS.index(kind)*18
    return rows(raw, start + 2*min(direction, 16-direction), 46, 23, direction > 8)


def campaign_sheet(data):
    """Pack only changed slots. Each optional head follows its hull on the same sheet."""
    pixels = []
    offsets = {}
    base = (data/'SHIPS3.HRM').read_bytes()

    def strip(frames):
        for row in zip(*frames, strict=True):
            pixels.append(b''.join(row).ljust(16*46, b'\0'))

    for path in sorted(data.glob('SHIPSC*.HRM')):
        raw = path.read_bytes()
        number = int(path.stem[6:])
        offsets[number] = {}
        for kind, starts in changed_slots(raw, base).items():
            offsets[number][kind] = len(pixels)
            count = 8 if kind == 54 else 3 if kind >= 55 else 16
            strip([hull_frame(raw, kind, starts[0], i) for i in range(count)])
            if kind in HEADS:
                strip([head_frame(raw, kind, i) for i in range(16)])
    if len(offsets) != 14:
        raise ValueError(f'Expected 14 CD campaign sprite banks, found {len(offsets)}')
    return pixels, offsets
