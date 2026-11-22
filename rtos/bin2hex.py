#!/usr/bin/env python3
"""bin2hex.py — convert a raw binary (objcopy -O binary of the IRAM image,
starting at address 0x00000000) into the word-per-line $readmemh format the
5-SIPP-ES testbench loads into IRAM.

Usage: python bin2hex.py <in.bin> <out.hex>

Each output line is one 32-bit little-endian word as 8 lowercase hex digits.
The testbench's $readmemh fills IRAM word 0,1,2,... in order, matching the
image's load address of 0."""
import sys
from pathlib import Path

def main():
    if len(sys.argv) != 3:
        print("usage: bin2hex.py <in.bin> <out.hex>", file=sys.stderr)
        sys.exit(2)
    data = Path(sys.argv[1]).read_bytes()
    # pad to a multiple of 4 bytes
    if len(data) % 4:
        data += b"\x00" * (4 - (len(data) % 4))
    words = []
    for i in range(0, len(data), 4):
        w = data[i] | (data[i+1] << 8) | (data[i+2] << 16) | (data[i+3] << 24)
        words.append(f"{w:08x}")
    out = Path(sys.argv[2])
    out.parent.mkdir(parents=True, exist_ok=True)
    out.write_text("\n".join(words) + "\n")
    print(f"[bin2hex] {len(words)} words -> {out}")

if __name__ == "__main__":
    main()
