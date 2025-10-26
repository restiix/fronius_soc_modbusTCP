#!/usr/bin/env python3
"""
inspect_regs.py - Hilfsprogramm zum Interpretieren von Modbus 16-bit-Registerwerten

Usage:
  # Analysiere manuell gegebene Registerwerte
  ./inspect_regs.py 65535 1 0 0 32768 65534

  # Oder lese direkt mit mbpoll (benutzt MBPOLL_PORT Umgebungsvariable, default 5021):
  ./inspect_regs.py --read --host homeassistant --slave 1 --start 40360 --count 6

Das Skript zeigt 16-bit signed/unsigned Werte und interpretiert je zwei Register
als 32-bit unsigned, signed und IEEE754 float in zwei Wortordnungen (high|low und low|high).
"""

import sys
import re
import struct
import subprocess
import argparse
import os


def parse_mbpoll_output(text):
    """
    Extrahiere nur die Werte aus echten Registerzeilen der Form
    [40360]:        65535 (-1)

    Vermeide Zahlen aus Header-Zeilen (z.B. IP 192.168.42.201 oder Port 502).
    """
    # Nur Zeilen, die mit [<addr>]: beginnen, berücksichtigen
    line_vals = []
    for line in text.splitlines():
        m = re.match(r"^\[\s*\d+\]:\s*(-?\d+)", line)
        if m:
            line_vals.append(int(m.group(1)))
    return line_vals


def read_with_mbpoll(host, slave, start, count, port):
    cmd = [
        'mbpoll', '-1', '-m', 'tcp', host, '-a', str(slave), '-t', '4', '-r', str(start),
        '-c', str(count), '-p', str(port)
    ]
    try:
        out = subprocess.check_output(cmd, stderr=subprocess.STDOUT, text=True)
    except subprocess.CalledProcessError as e:
        out = e.output
    return parse_mbpoll_output(out), out


def u16(v):
    return v & 0xFFFF


def s16(v):
    v = u16(v)
    return struct.unpack('>h', struct.pack('>H', v))[0]


def interpret_pair(high, low):
    # high, low are 16-bit unsigned ints as read from modbus
    results = []
    # Big-endian word order: [high][low]
    be_bytes = struct.pack('>HH', u16(high), u16(low))
    # Swapped word order: [low][high]
    sw_bytes = struct.pack('>HH', u16(low), u16(high))

    for name, b in (('BE word', be_bytes), ('SWAPPED word', sw_bytes)):
        u32 = struct.unpack('>I', b)[0]
        i32 = struct.unpack('>i', b)[0]
        try:
            f32 = struct.unpack('>f', b)[0]
        except Exception:
            f32 = float('nan')
        results.append((name, u32, i32, f32))
    return results


def main():
    parser = argparse.ArgumentParser(description='Interpret Modbus 16-bit register values')
    parser.add_argument('vals', nargs='*', help='16-bit register values (decimal)')
    parser.add_argument('--read', action='store_true', help='Read registers using mbpoll')
    parser.add_argument('--host', default=os.environ.get('GEN24_IP', 'homeassistant'))
    parser.add_argument('--port', type=int, default=int(os.environ.get('MBPOLL_PORT', '5021')))
    parser.add_argument('--slave', type=int, default=1)
    parser.add_argument('--start', type=int, default=40360)
    parser.add_argument('--count', type=int, default=6)
    args = parser.parse_args()

    regs = []
    raw_out = None

    if args.read:
        regs, raw_out = read_with_mbpoll(args.host, args.slave, args.start, args.count, args.port)
        print('--- RAW mbpoll output (captured) ---')
        print(raw_out)
        print('--- end raw output ---\n')

    if args.vals:
        regs = [int(v) for v in args.vals]

    if not regs:
        print('Keine Registerwerte. Gib Werte als Argumente an oder nutze --read.')
        sys.exit(2)

    print('16-bit registers:')
    for i, v in enumerate(regs):
        print(f'  [{i}] = {v} (u16) ; s16 = {s16(v)}')

    if len(regs) % 2 != 0:
        print('\nWarnung: ungerade Anzahl an Registern; das letzte Paar ist unvollständig.')

    print('\nInterpretiere Paare als 32-bit:')
    for i in range(0, len(regs) - 1, 2):
        a = regs[i]
        b = regs[i+1]
        print(f'Pair registers [{i}],[{i+1}] = {a}, {b}')
        results = interpret_pair(a, b)
        for name, u32, i32, f32 in results:
            print(f'  {name}: u32={u32} ; i32={i32} ; float={f32}')
        print('')


if __name__ == '__main__':
    main()
