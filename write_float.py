#!/usr/bin/env python3#!/usr/bin/env python3

""""""

write_float.py - Schreibe eine IEEE754 Float32 in zwei Holding-Register per mbpoll.write_float.py - write a 32-bit float to a Modbus register (two 16-bit registers)



Aufruf:Usage:

  write_float.py <host> <port> <unit> <register> <value> [--order be|swap]    ./write_float.py <host> <port> <unit> <address> <float_value> [--order be|swap]



- host:    Modbus/TCP Hostname oder IPExample:

- port:    Modbus/TCP Port (z. B. 502)    ./write_float.py 192.168.42.201 502 1 40360 95.0 --order be

- unit:    Slave-ID / Unit-ID (z. B. 1)

- register:Start-Register (Holding)This script requires pymodbus (tested with 2.5.3).

- value:   Float-Wert (z. B. 95.0)"""

- --order: Wortreihenfolge; "be"=HighWord zuerst (Default), "swap"=LowWord zuerstimport sys

from pymodbus.client.sync import ModbusTcpClient as ModbusClient

Voraussetzung: mbpoll ist installiert und im PATH.from pymodbus.payload import BinaryPayloadBuilder

"""from pymodbus.constants import Endian



import argparse

import structdef main():

import subprocess    if len(sys.argv) < 6:

import sys        print('Usage: write_float.py <host> <port> <unit> <address> <float_value> [--order be|swap]')

        sys.exit(2)



def run_mbpoll(host: str, port: int, unit: int, reg: int, val: int) -> None:    host = sys.argv[1]

    cmd = [    port = int(sys.argv[2])

        'mbpoll', '-1', '-m', 'tcp', host,    unit = int(sys.argv[3])

        '-a', str(unit), '-t', '4', '-r', str(reg), str(int(val)), '-p', str(port)    address = int(sys.argv[4])

    ]    value = float(sys.argv[5])

    try:    order = 'be'

        subprocess.check_call(cmd, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)    if len(sys.argv) >= 8 and sys.argv[6] == '--order':

    except FileNotFoundError:        order = sys.argv[7].lower()

        print('ERROR: mbpoll nicht gefunden. Bitte installieren und PATH prüfen.', file=sys.stderr)        if order not in ('be', 'swap'):

        sys.exit(2)            print('invalid --order, use be|swap')

    except subprocess.CalledProcessError as e:            sys.exit(2)

        print(f'ERROR: mbpoll Schreibfehler @ {reg}: exit {e.returncode}', file=sys.stderr)

        sys.exit(1)    client = ModbusClient(host, port=port, timeout=5)

    if not client.connect():

        print('connect failed')

def main() -> None:        sys.exit(3)

    ap = argparse.ArgumentParser()

    ap.add_argument('host')    # wordorder Big = [high][low]; Little = swapped words [low][high]

    ap.add_argument('port', type=int)    wordorder = Endian.Big if order == 'be' else Endian.Little

    ap.add_argument('unit', type=int)    builder = BinaryPayloadBuilder(byteorder=Endian.Big, wordorder=wordorder)

    ap.add_argument('register', type=int)    builder.add_32bit_float(value)

    ap.add_argument('value', type=float)    regs = builder.to_registers()

    ap.add_argument('--order', choices=['be', 'swap'], default='be')

    args = ap.parse_args()    # pymodbus uses zero-based addressing in write_registers

    start = address - 1

    # Float32 packen (big-endian bytes)    rr = client.write_registers(start, regs, unit=unit)

    packed = struct.pack('>f', float(args.value))    if rr.isError():

    hi, lo = struct.unpack('>HH', packed)        print('write failed:', rr)

    if args.order == 'be':        client.close()

        words = (hi, lo)        sys.exit(4)

    else:  # swap

        words = (lo, hi)    print('wrote float', value, 'to', host, port, 'unit', unit, 'address', address, 'order', order)

    client.close()

    # Schreiben: erstes Wort @register, zweites @register+1

    run_mbpoll(args.host, args.port, args.unit, args.register, words[0])

    run_mbpoll(args.host, args.port, args.unit, args.register + 1, words[1])if __name__ == '__main__':

    main()

    print(f'OK: float {args.value} -> regs {args.register},{args.register+1} ({words[0]},{words[1]}) order={args.order}')


if __name__ == '__main__':
    main()
