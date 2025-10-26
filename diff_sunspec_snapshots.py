#!/usr/bin/env python3
"""
diff_sunspec_snapshots.py - Vergleicht zwei Snapshots (CSV: addr,value) und
meldet geänderte Register. Interpretiert zusätzlich Paare als int+SF sowie
Float32 (BE/Swap), wenn sowohl addr als auch addr+1 sich geändert haben.

Beispiel:
  ./diff_sunspec_snapshots.py snapshots/snapA.csv snapshots/snapB.csv
"""

import argparse
import csv
import os
import struct
import sys


def load_csv(path):
    if not os.path.isfile(path):
        print(f'Fehler: Datei nicht gefunden: {path}')
        sys.exit(2)
    d = {}
    with open(path, newline='') as f:
        for i, row in enumerate(csv.reader(f)):
            if not row:
                continue
            if i == 0:
                # optional header addr,value
                continue
            try:
                addr = int(row[0]); val = int(row[1])
            except Exception:
                print(f'Fehlerhafte Zeile in {path}: {row}')
                sys.exit(2)
            d[addr] = val
    return d


def to_sf(v, sf):
    sf = sf & 0xFFFF
    if sf >= 0x8000:
        sf -= 0x10000
    if sf < -6 or sf > 6:
        return None
    return float(v) * (10.0 ** sf)


def be_float(h, l):
    b = struct.pack('>HH', h & 0xFFFF, l & 0xFFFF)
    return struct.unpack('>f', b)[0]


def sw_float(h, l):
    b = struct.pack('>HH', l & 0xFFFF, h & 0xFFFF)
    return struct.unpack('>f', b)[0]


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument('snapA')
    ap.add_argument('snapB')
    ap.add_argument('--old', type=float, help='Alter UI-Wert (zur Filterung)')
    ap.add_argument('--new', type=float, help='Neuer UI-Wert (zur Filterung)')
    ap.add_argument('--tolerance', type=float, default=0.5, help='Toleranz für Float-Vergleich')
    args = ap.parse_args()

    A = load_csv(args.snapA)
    B = load_csv(args.snapB)
    addrs = sorted(set(A.keys()) | set(B.keys()))

    changes = []
    for addr in addrs:
        av = A.get(addr); bv = B.get(addr)
        if av is None or bv is None:
            continue
        if av != bv:
            changes.append(addr)

    if not changes:
        print('Keine Änderungen gefunden.')
        return

    # Optional Filter: nur passende Kandidaten zum UI-Wechsel
    filtered_hits = []
    def approx(x, y):
        try:
            return abs(float(x) - float(y)) <= args.tolerance
        except Exception:
            return False

    # Direct u16 and fixed-point heuristics
    print('Geänderte Einzelregister (u16):')
    for addr in changes:
        a, b = A[addr], B[addr]
        print(f'  {addr}: {a} -> {b}')
        if args.old is not None and args.new is not None:
            # direct int match
            if approx(a, args.old) and approx(b, args.new):
                filtered_hits.append((addr, 'u16', a, b))
            # fixed point heuristics
            for name, div in (('u16x0.1', 10.0), ('u16x0.01', 100.0), ('u16x0.001', 1000.0)):
                if approx(a / div, args.old) and approx(b / div, args.new):
                    filtered_hits.append((addr, name, a / div, b / div))

    print('\nKandidaten (Paare):')
    for addr in changes:
        for start in (addr-1, addr):
            if start < 0:
                continue
            if (start in A and start+1 in A and start in B and start+1 in B):
                ah, al = A[start], A[start+1]
                bh, bl = B[start], B[start+1]
                if (ah, al) != (bh, bl):
                    sfA = to_sf(ah, al)
                    sfB = to_sf(bh, bl)
                    fbeA = be_float(ah, al); fbeB = be_float(bh, bl)
                    fswA = sw_float(ah, al); fswB = sw_float(bh, bl)
                    print(f'  {start}/{start+1}: int+SF {sfA} -> {sfB} | float-be {fbeA} -> {fbeB} | float-swap {fswA} -> {fswB}')
                    if args.old is not None and args.new is not None:
                        if (sfA is not None and sfB is not None) and approx(sfA, args.old) and approx(sfB, args.new):
                            filtered_hits.append((start, 'int+SF', sfA, sfB))
                        if approx(fbeA, args.old) and approx(fbeB, args.new):
                            filtered_hits.append((start, 'float-be', fbeA, fbeB))
                        if approx(fswA, args.old) and approx(fswB, args.new):
                            filtered_hits.append((start, 'float-swap', fswA, fswB))

    if args.old is not None and args.new is not None:
        if filtered_hits:
            print('\nTreffer passend zu --old/--new:')
            for addr, mode, va, vb in filtered_hits:
                if 'u16' in mode:
                    print(f'  {addr} ({mode}): {va} -> {vb}')
                else:
                    print(f'  {addr}/{addr+1} ({mode}): {va} -> {vb}')
        else:
            print('\nKeine passenden Treffer zu --old/--new gefunden.')


if __name__ == '__main__':
    main()
