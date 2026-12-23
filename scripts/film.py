#!/usr/bin/env python3
"""Joins numbered PNG files into one moving PNG: film.py folder out.png

The first file is the whole picture; the others replace its top. GitHub plays the result, and
unlike a GIF it keeps soft, see-through edges.
"""
import pathlib, struct, sys, zlib


def chunks(data):
    at = 8
    while at < len(data):
        size, kind = struct.unpack(">I4s", data[at:at + 8])
        yield kind, data[at + 8:at + 8 + size]
        at += size + 12


def chunk(kind, body):
    return struct.pack(">I", len(body)) + kind + body + struct.pack(">I", zlib.crc32(kind + body))


frames = [list(chunks(path.read_bytes())) for path in sorted(pathlib.Path(sys.argv[1]).glob("*.png"))]
header = frames[0][0][1]
out = [b"\x89PNG\r\n\x1a\n", chunk(b"IHDR", header), chunk(b"sRGB", b"\0"), chunk(b"acTL", struct.pack(">II", len(frames), 0))]
order = 0
for at, frame in enumerate(frames):
    size = frame[0][1]
    assert size[8:] == header[8:], "every file needs the same kind of pixels"
    width, height = struct.unpack(">II", size[:8])
    out.append(chunk(b"fcTL", struct.pack(">IIIIIHHBB", order, width, height, 0, 0, 1, 10, 0, 0)))
    order += 1
    pixels = zlib.compress(zlib.decompress(b"".join(body for kind, body in frame if kind == b"IDAT")), 9)
    if at == 0:
        out.append(chunk(b"IDAT", pixels))
    else:
        out.append(chunk(b"fdAT", struct.pack(">I", order) + pixels))
        order += 1
out.append(chunk(b"IEND", b""))
pathlib.Path(sys.argv[2]).write_bytes(b"".join(out))
