#!/usr/bin/env python3
"""
dump_sunspec_snapshot.py - Erstellt einen Snapshot aller SunSpec Holding-Register
auf Basis der Modelltabelle ab 40001. Ergebnis ist eine CSV mit Spalten: addr,value.

Beispiel:
  ./dump_sunspec_snapshot.py --host 192.168.42.201 --port 502 --unit 1 \
    --out snapshots/snapA.csv
"""

import argparse
import csv
import os
import re
import subprocess
from typing import List, Tuple


def read_regs(host: str, port: int, unit: int, address: int, count: int) -> Tuple[List[int], str]:
    cmd = ['mbpoll', '-1', '-m', 'tcp', host, '-a', str(unit), '-t', '4', '-r', str(address), '-c', str(count), '-p', str(port)]
    try:
        out = subprocess.check_output(cmd, stderr=subprocess.STDOUT, text=True)
    except subprocess.CalledProcessError as e:
        out = e.output
    vals = []
    for line in out.splitlines():
        m = re.match(r"^\[\s*\d+\]:\s*(-?\d+)", line)
        if m:
            vals.append(int(m.group(1)))
    return vals, out


def list_models(host: str, port: int, unit: int, base: int = 40001):
    vals, _ = read_regs(host, port, unit, base, 2)
    if len(vals) < 2:
        raise RuntimeError('SunSpec Header nicht lesbar')
    models = []
    ptr = base + 2
    for _ in range(500):
        pair, _ = read_regs(host, port, unit, ptr, 2)
        if len(pair) != 2:
            break
        mid, mlen = pair[0], pair[1]
        if mid in (0, 0xFFFF):
            break
        start = ptr + 2
        end = start + mlen - 1
        models.append((mid, mlen, start, end))
        ptr = end + 1
    return models


def snapshot(host: str, port: int, unit: int, models):
    data = {}
    for mid, mlen, start, end in models:
        count = end - start + 1
        vals, _ = read_regs(host, port, unit, start, count)
        if len(vals) != count:
            # Graceful: fill what we have
            for i, v in enumerate(vals):
                data[start + i] = v
        else:
            for i, v in enumerate(vals):
                data[start + i] = v
    return data


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument('--host', required=True)
    ap.add_argument('--port', type=int, default=502)
    ap.add_argument('--unit', type=int, default=1)
    ap.add_argument('--out', required=True)
    args = ap.parse_args()

    models = list_models(args.host, args.port, args.unit)
    snap = snapshot(args.host, args.port, args.unit, models)

    os.makedirs(os.path.dirname(args.out), exist_ok=True)
    with open(args.out, 'w', newline='') as f:
        w = csv.writer(f)
        w.writerow(['addr', 'value'])
        for addr in sorted(snap.keys()):
            w.writerow([addr, snap[addr]])
    print(f'Wrote snapshot: {args.out} (registers: {len(snap)})')


if __name__ == '__main__':
    main()
