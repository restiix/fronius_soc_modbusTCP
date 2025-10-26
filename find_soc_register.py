#!/usr/bin/env python3
"""
find_soc_register.py - Suche nach einem Register, das einem Zielwert (z.B. SoC-Reserve)
entspricht. Prüft mehrere Interpretationen: u16, int+SF (wenn SF plausibel), Float32 BE/Swap.

Beispiel:
  ./find_soc_register.py --host 192.168.42.201 --port 502 --unit 1 \
      --start 40340 --end 40400 --target 95 --tolerance 0.5

Hinweis: Setze vorher im WR-Webinterface einen auffälligen Zielwert (z.B. 37%)
und starte anschließend diesen Scan, um die Leseregister-Adresse zu finden.
"""

import argparse
import subprocess
import re
import struct
from typing import List, Tuple, Optional


def mbpoll_read(host: str, port: int, unit: int, address: int, count: int) -> Tuple[List[int], str]:
    cmd = ['mbpoll', '-1', '-m', 'tcp', host, '-a', str(unit), '-t', '4', '-r', str(address), '-c', str(count), '-p', str(port)]
    try:
        out = subprocess.check_output(cmd, stderr=subprocess.STDOUT, text=True)
    except subprocess.CalledProcessError as e:
        out = e.output
    # Parse only lines like: [40360]:        65535 (-1)
    vals = []
    for line in out.splitlines():
        m = re.match(r"^\[\s*\d+\]:\s*(-?\d+)", line)
        if m:
            vals.append(int(m.group(1)))
    return vals, out


def to_sfloat(value: int, sf_raw: int) -> Optional[float]:
    # int+SF where sf is signed 16-bit power of 10 exponent
    # Typical SF are small (-3..3). If not small, ignore.
    if sf_raw is None:
        return None
    sf = sf_raw & 0xFFFF
    if sf >= 0x8000:
        sf -= 0x10000
    if sf < -6 or sf > 6:
        return None
    try:
        return float(value) * (10.0 ** sf)
    except Exception:
        return None


def be_float_from_pair(h: int, l: int) -> float:
    b = struct.pack('>HH', h & 0xFFFF, l & 0xFFFF)
    return struct.unpack('>f', b)[0]


def sw_float_from_pair(h: int, l: int) -> float:
    b = struct.pack('>HH', l & 0xFFFF, h & 0xFFFF)
    return struct.unpack('>f', b)[0]


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument('--host', required=True)
    ap.add_argument('--port', type=int, default=502)
    ap.add_argument('--unit', type=int, default=1)
    ap.add_argument('--start', type=int, required=True)
    ap.add_argument('--end', type=int, required=True)
    ap.add_argument('--target', type=float, required=True)
    ap.add_argument('--tolerance', type=float, default=0.5)
    args = ap.parse_args()

    target = args.target
    tol = args.tolerance
    matches = []

    for addr in range(args.start, args.end + 1):
        # Try read one u16
        vals, out = mbpoll_read(args.host, args.port, args.unit, addr, 1)
        if len(vals) == 1:
            v = vals[0] & 0xFFFF
            # direct u16 match
            if 0 <= target <= 65535 and abs(v - target) <= (0 if target.is_integer() else tol):
                matches.append((addr, 'u16', float(v)))
            # heuristic fixed-point scalings
            for scale_name, div in (('u16x0.1', 10.0), ('u16x0.01', 100.0), ('u16x0.001', 1000.0)):
                vv = v / div
                if abs(vv - target) <= tol:
                    matches.append((addr, scale_name, vv))

        # Try read two for pair interpretations
        vals2, out2 = mbpoll_read(args.host, args.port, args.unit, addr, 2)
        if len(vals2) == 2:
            h, l = vals2[0] & 0xFFFF, vals2[1] & 0xFFFF
            # int+SF if second plausibly is SF
            sf_val = to_sfloat(h, l)
            if sf_val is not None and abs(sf_val - target) <= tol:
                matches.append((addr, 'int+SF', sf_val))
            # Float BE
            try:
                f_be = be_float_from_pair(h, l)
                if abs(f_be - target) <= tol:
                    matches.append((addr, 'float-be', f_be))
            except Exception:
                pass
            # Float swapped
            try:
                f_sw = sw_float_from_pair(h, l)
                if abs(f_sw - target) <= tol:
                    matches.append((addr, 'float-swap', f_sw))
            except Exception:
                pass

    if matches:
        print('Gefundene Kandidaten (addr, mode, value):')
        for a, m, v in matches:
            print(f'  {a:5d}  {m:10s}  {v}')
    else:
        print('Keine Kandidaten im angegebenen Bereich gefunden.')


if __name__ == '__main__':
    main()
