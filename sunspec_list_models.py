#!/usr/bin/env python3
"""
sunspec_list_models.py - Liest die SunSpec Modbus Modelltabelle ab 40001 und listet
alle Modelle mit Start-/Endadresse auf.

Voraussetzung: mbpoll vorhanden.

Beispiel:
  ./sunspec_list_models.py --host 192.168.42.201 --port 502 --unit 1
"""

import argparse
import re
import subprocess


def read_regs(host: str, port: int, unit: int, address: int, count: int):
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


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument('--host', required=True)
    ap.add_argument('--port', type=int, default=502)
    ap.add_argument('--unit', type=int, default=1)
    ap.add_argument('--base', type=int, default=40001)
    ap.add_argument('--max-steps', type=int, default=500)
    args = ap.parse_args()

    base = args.base
    # Verify SunSpec header 'SunS' at base
    vals, _ = read_regs(args.host, args.port, args.unit, base, 2)
    if len(vals) < 2:
        print('Fehler: SunSpec Header nicht lesbar.')
        return
    # Expected: 0x5375 0x6e53 (21365, 28243)
    if not (vals[0] == 21365 and vals[1] == 28243):
        print(f'Warnung: Header != SunS ({vals}) — fahre trotzdem fort.')

    ptr = base + 2  # first model id at base+2
    models = []
    for i in range(args.max-steps if hasattr(args, 'max-steps') else args.max_steps):
        pair, _ = read_regs(args.host, args.port, args.unit, ptr, 2)
        if len(pair) != 2:
            print(f'Abbruch: Konnte Model-ID/Länge bei {ptr} nicht lesen.')
            break
        mid, mlen = pair[0], pair[1]
        if mid in (0, 0xFFFF):
            print(f'Ende bei {ptr}: Model-ID {mid}.')
            break
        start = ptr + 2
        end = start + mlen - 1
        models.append((mid, mlen, start, end))
        ptr = start + mlen  # next model id

    if models:
        print('SunSpec Modelle: (ID, Len, Start, Ende)')
        for mid, mlen, start, end in models:
            print(f'  ID={mid:5d}  Len={mlen:4d}  Start={start:5d}  Ende={end:5d}')
        print(f'Gesamter Bereich: {base} .. {models[-1][3]} (inkl.)')
    else:
        print('Keine Modelle gefunden (unerwartet).')


if __name__ == '__main__':
    main()
