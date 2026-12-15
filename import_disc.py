"""Read the supplied CloneCD image, without mounting it or running its installer."""
import configparser
import hashlib
import json
from pathlib import Path
import re
import wave
import zipfile

ROOT = Path(__file__).resolve().parent
OUT = ROOT / 'original'
BASE = OUT / 'disc' / 'STARCOM'
SECTOR = 2352
BLOCK = 2048


def checksum(data):
    return hashlib.sha256(data).hexdigest()


def cd_edc_table():
    table = []
    for value in range(256):
        for _ in range(8):
            value = (value >> 1) ^ (0xd8018001 if value & 1 else 0)
        table.append(value)
    return table


def read_tracks():
    toc = configparser.ConfigParser()
    toc.read(BASE.with_suffix('.ccd'))
    end_data = toc.getint('TRACK 2', 'INDEX 0')
    audio_start = toc.getint('TRACK 2', 'INDEX 1')
    end = toc.getint('Entry 2', 'PLBA')
    image = BASE.with_suffix('.img')
    if image.stat().st_size != end * SECTOR or not (16 < end_data < audio_start < end):
        raise ValueError('Disc size or track layout differs from the CCD file')
    table = cd_edc_table()
    data = bytearray()
    errors = []
    with image.open('rb') as src:
        for i in range(end_data):
            sector = src.read(SECTOR)
            if sector[15] != 2 or sector[16:20] != sector[20:24]:
                raise ValueError(f'Unexpected sector format at {i}')
            if sector[18] & 32:  # Mode 2 Form 2 padding outside the volume
                break
            value = 0
            for b in sector[16:2072]:
                value = (value >> 8) ^ table[(value ^ b) & 255]
            if value != int.from_bytes(sector[2072:2076], 'little'):
                errors.append(i)
            data.extend(sector[24:2072])
        if errors:
            raise ValueError(f'Failed CD-ROM EDC at {len(errors)} sectors: {errors[:10]}')
        src.seek(audio_start * SECTOR)
        with wave.open(str(OUT / 'track02.wav'), 'wb') as wav:
            wav.setparams((2, 2, 44100, 0, 'NONE', 'not compressed'))
            while chunk := src.read(SECTOR * 256):
                wav.writeframesraw(chunk)
    print(f'{len(data)//BLOCK} sectors checked. CD audio {(end-audio_start)/75:.2f} s.')
    return data


def iso_files(data):
    pvd = data[16*BLOCK:17*BLOCK]
    if pvd[:7] != b'\x01CD001\x01' or int.from_bytes(pvd[128:130], 'little') != BLOCK:
        raise ValueError('No supported ISO-9660 volume')
    if int.from_bytes(pvd[80:84], 'little') * BLOCK > len(data):
        raise ValueError('Truncated volume')
    seen = set()

    def extent(record):
        start = int.from_bytes(record[2:6], 'little') * BLOCK
        size = int.from_bytes(record[10:14], 'little')
        if start + size > len(data):
            raise ValueError('Invalid ISO extent')
        return start, data[start:start+size]

    def walk(directory, prefix):
        start, contents = extent(directory)
        if start in seen:
            raise ValueError('Duplicate directory')
        seen.add(start)
        pos = 0
        while pos < len(contents):
            size = contents[pos]
            if not size:
                pos += BLOCK - pos % BLOCK
                continue
            row = contents[pos:pos+size]
            pos += size
            name = row[33:33+row[32]]
            if name in (b'\0', b'\1'):
                continue
            name = name.decode('ascii').split(';')[0]
            if not re.fullmatch(r'[A-Z0-9_]+(?:\.[A-Z0-9_]+)?', name):
                raise ValueError(f'Unexpected disc entry {name!r}')
            if row[25] & 2:
                yield from walk(row, prefix + name + '/')
            else:
                yield prefix + name, extent(row)[1]
    yield from walk(pvd[156:], '')


def main():
    demo = ROOT / 'export/starcom-recovered.zip'
    with zipfile.ZipFile(demo) as archive:
        hashes = {n:checksum(archive.read(n)) for n in archive.namelist() if not n.endswith('/')}
    inventory = []
    for name, data in iso_files(read_tracks()):
        path = OUT / 'cd' / name
        path.parent.mkdir(parents=True, exist_ok=True)
        path.write_bytes(data)
        key = name.removeprefix('STARCOM/')
        sha = checksum(data)
        old = hashes.pop(key, None)
        status = 'identical' if old == sha else 'changed' if old else 'disc_only'
        inventory.append(dict(path=name, bytes=len(data), sha256=sha, demo_sha256=old, status=status))
    result = dict(files=inventory, demo_only=sorted(hashes))
    (OUT / 'comparison.json').write_text(json.dumps(result, indent=2)+'\n')
    print(len(inventory), 'files. Differences:', [x['path'] for x in inventory if x['status']=='changed'])
    print('Only in demo:', sorted(hashes))


if __name__ == '__main__':
    main()
