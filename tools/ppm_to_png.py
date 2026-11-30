#!/usr/bin/env python3
"""Turn the ASCII P3 PPM from tb_capture into a PNG. Uses only the stdlib."""

import struct
import sys
import zlib


def read_p3(path):
	tokens = []
	with open(path) as handle:
		for line in handle:
			tokens.extend(line.split("#", 1)[0].split())
	if tokens[0] != "P3":
		raise SystemExit("expected an ASCII P3 PPM")
	width, height, maxv = (int(tokens[1]), int(tokens[2]), int(tokens[3]))
	values = tokens[4:]
	if maxv != 255 or len(values) != width * height * 3:
		raise SystemExit("unexpected PPM size or depth")
	return width, height, bytes(int(v) for v in values)


def png(width, height, rgb):
	def chunk(tag, data):
		crc = zlib.crc32(tag + data) & 0xFFFFFFFF
		return struct.pack(">I", len(data)) + tag + data + struct.pack(">I", crc)

	rows = b"".join(b"\x00" + rgb[y * width * 3:(y + 1) * width * 3] for y in range(height))
	ihdr = struct.pack(">IIBBBBB", width, height, 8, 2, 0, 0, 0)
	return b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", ihdr) + chunk(b"IDAT", zlib.compress(rows, 9)) + chunk(b"IEND", b"")


def main():
	if len(sys.argv) != 3:
		raise SystemExit("usage: ppm_to_png.py SRC.ppm DST.png")
	width, height, rgb = read_p3(sys.argv[1])
	with open(sys.argv[2], "wb") as handle:
		handle.write(png(width, height, rgb))


if __name__ == "__main__":
	main()
