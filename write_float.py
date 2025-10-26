#!/usr/bin/env python3
"""
write_float.py - write a 32-bit float to a Modbus register (two 16-bit registers)

Usage:
    ./write_float.py <host> <port> <unit> <address> <float_value> [--order be|swap]

Example:
    ./write_float.py 192.168.42.201 502 1 40360 95.0 --order be

This script requires pymodbus (tested with 2.5.3).
"""
import sys
from pymodbus.client.sync import ModbusTcpClient as ModbusClient
from pymodbus.payload import BinaryPayloadBuilder
from pymodbus.constants import Endian


def main():
    if len(sys.argv) < 6:
        print('Usage: write_float.py <host> <port> <unit> <address> <float_value> [--order be|swap]')
        sys.exit(2)

    host = sys.argv[1]
    port = int(sys.argv[2])
    unit = int(sys.argv[3])
    address = int(sys.argv[4])
    value = float(sys.argv[5])
    order = 'be'
    if len(sys.argv) >= 8 and sys.argv[6] == '--order':
        order = sys.argv[7].lower()
        if order not in ('be', 'swap'):
            print('invalid --order, use be|swap')
            sys.exit(2)

    client = ModbusClient(host, port=port, timeout=5)
    if not client.connect():
        print('connect failed')
        sys.exit(3)

    # wordorder Big = [high][low]; Little = swapped words [low][high]
    wordorder = Endian.Big if order == 'be' else Endian.Little
    builder = BinaryPayloadBuilder(byteorder=Endian.Big, wordorder=wordorder)
    builder.add_32bit_float(value)
    regs = builder.to_registers()

    # pymodbus uses zero-based addressing in write_registers
    start = address - 1
    rr = client.write_registers(start, regs, unit=unit)
    if rr.isError():
        print('write failed:', rr)
        client.close()
        sys.exit(4)

    print('wrote float', value, 'to', host, port, 'unit', unit, 'address', address, 'order', order)
    client.close()


if __name__ == '__main__':
    main()
