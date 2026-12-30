"""Render the two native overlay sizes from Star Command Revolution CD 1.0."""
from pathlib import Path
import struct
import subprocess

ROOT = Path(__file__).resolve().parents[1]
CD = ROOT / 'original/cd/STARCOM'
WIDTH, HEIGHT = 6 * 56, 90


def stamp(canvas, raw, start, size, cx, cy):
    for y in range(size):
        row = start + (size - 1 - y) * size
        dst = (cy - size // 2 + y) * WIDTH + cx - size // 2
        for x, color in enumerate(raw[row:row + size]):
            if color:
                canvas[dst + x] = color


def main():
    code = (CD / 'STARCOM.EXE').read_bytes()[0x1d000:]
    assert struct.unpack_from('<6I', code, 0x8650) == (
        0x8dfa, 0x8dfa, 0x8e81, 0x8ed0, 0x8dfa, 0x8dfa)
    misc = (CD / 'DATA/MISC.HRM').read_bytes()
    ships = (CD / 'DATA/SHIPS0.HRM').read_bytes()
    rgb = (ROOT / 'original/palette.rgb').read_bytes()
    palette = [rgb[i:i+3] for i in range(0, 768, 3)]
    palette[0] = bytes((7, 17, 32))
    frames = []
    for frame in range(9):
        canvas = bytearray(WIDTH * HEIGHT)
        for channel in range(6):
            cx = 28 + channel * 56
            for size, cy, block, offset in [(46, 28, 866, 1440746), (23, 71, 1126, 1542314)]:
                stamp(canvas, ships, block * 529, size, cx, cy)
                if frame < 8:
                    start = offset + (channel * 8 + frame) * size**2
                    stamp(canvas, misc, start, size, cx, cy)
        frames.append(b''.join(palette[i] for i in canvas))
    # Eight game ticks followed by a pause so the bare hulls are visible.
    subprocess.run([
        'ffmpeg', '-v', 'error', '-y', '-f', 'rawvideo', '-pix_fmt', 'rgb24',
        '-s', f'{WIDTH}x{HEIGHT}', '-framerate', '20', '-i', '-',
        '-filter_complex', 'scale=iw*3:ih*3:flags=neighbor,split[a][b];'
        '[a]palettegen[p];[b][p]paletteuse=dither=none', '-loop', '0',
        str(ROOT / 'docs/images/overlays.gif')
    ], input=b''.join(frames) + frames[-1]*11, check=True)


if __name__ == '__main__':
    main()
