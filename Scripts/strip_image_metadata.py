#!/usr/bin/env python3
"""Remove PNG/JPEG metadata losslessly; preserve encoded pixels and color profiles."""
from pathlib import Path
import struct
import sys


def check_orientation(data):
    if data.startswith(b"Exif\0\0"):
        data = data[6:]
    if data[:2] not in (b"II", b"MM"):
        return
    endian = "<" if data[:2] == b"II" else ">"
    offset = struct.unpack_from(endian + "I", data, 4)[0]
    count = struct.unpack_from(endian + "H", data, offset)[0]
    for index in range(count):
        position = offset + 2 + index * 12
        tag = struct.unpack_from(endian + "H", data, position)[0]
        if tag == 274 and struct.unpack_from(endian + "H", data, position + 8)[0] != 1:
            raise ValueError("Normalize image orientation before stripping EXIF")


def strip_metadata(path):
    path = Path(path)
    data = path.read_bytes()
    if data.startswith(b"\x89PNG\r\n\x1a\n"):
        result = bytearray(data[:8])
        offset = 8
        while offset < len(data):
            length = int.from_bytes(data[offset:offset + 4], "big")
            kind = data[offset + 4:offset + 8]
            end = offset + length + 12
            if end > len(data):
                raise ValueError(f"Invalid PNG: {path}")
            if kind == b"eXIf":
                check_orientation(data[offset + 8:end - 4])
            if kind not in (b"eXIf", b"tEXt", b"iTXt", b"zTXt"):
                result.extend(data[offset:end])
            offset = end
    elif data.startswith(b"\xff\xd8"):
        result = bytearray(data[:2])
        offset = 2
        while offset < len(data):
            if data[offset] != 255:
                raise ValueError(f"Invalid JPEG: {path}")
            marker = data[offset + 1]
            if marker == 0xDA:  # Preserve the compressed scan and all pixel data verbatim.
                result.extend(data[offset:])
                break
            length = int.from_bytes(data[offset + 2:offset + 4], "big")
            end = offset + 2 + length
            if length < 2 or end > len(data):
                raise ValueError(f"Invalid JPEG: {path}")
            if marker == 0xE1:
                check_orientation(data[offset + 4:end])
            if marker not in (0xE1, 0xED, 0xFE):  # EXIF/XMP, Photoshop/IPTC, comments.
                result.extend(data[offset:end])
            offset = end
    else:
        raise ValueError(f"Expected a PNG or JPEG: {path}")
    if bytes(result) != data:
        path.write_bytes(result)
    return len(data) - len(result)


if __name__ == "__main__":
    for argument in sys.argv[1:]:
        removed = strip_metadata(argument)
        print(f"{argument}: removed {removed} metadata bytes")
