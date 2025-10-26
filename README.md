# Modbus TCP control for Fronius GEN24

This folder contains tools to inspect and control a Fronius GEN24 inverter and BYD storage via Modbus/TCP. The main task covered is setting the battery Reserve-SoC reliably, including proxy vs. direct access, scaling, and verification.

modTCP registers are taken from https://manuals.fronius.com/html/4204102649/de.html#0_m_0000016557

## Prerequisites

- Linux with bash
- mbpoll (CLI Modbus master)
- Python 3
- For float tests and some tooling: `pymodbus` (tested with 2.5.3)
  - Optional install: `pip install pymodbus==2.5.3`

## Set Reserve-SoC

Script: `set_soc.sh`

- Default behavior uses the HomeAssistant/evcc Modbus proxy host `homeassistant:5021`.
- You can explicitly target the inverter directly using `--direct [IP:PORT]`.
- Reserve-SoC is written using the SunSpec Storage model (ID 124):
  - Value register: 40361 (MinRsvPct, u16)
  - Scale factor: 40375 (MinRsvPct_SF, sunssf; typically -2)
- The script reads the scale factor, computes the raw integer, writes it, and (by default) verifies via int+SF.

Load source policy (grid charging):

- By default the script enforces PV-only charging by setting ChaGriSet = 0.
- To allow charging from grid explicitly, pass `--load GRID` (ChaGriSet = 1).
- Default ChaGriSet address is 40371 (enum16: 0=PV, 1=GRID). Override with `--grid-flag-addr <addr>` if needed.
- Note: ChaGriSet is AND-combined with the UI checkbox “Batterieladung aus EVU Netz erlauben”. Ensure that checkbox is enabled so the flag takes effect.

Examples:

```bash
# Set to 95% via proxy (default)
./set_soc.sh 95

# Direct to inverter at 192.168.42.201:502
./set_soc.sh --direct 192.168.42.201:502 95

# Same as above but with debug output
./set_soc.sh --direct 192.168.42.201:502 --debug 95

# Allow charging from grid (ChaGriSet=1) and set 80%
./set_soc.sh --load GRID 80

# PV-only (default); you can be explicit too
./set_soc.sh --load PV 80

# Set charge/discharge limits (InWRte/OutWRte) and target SoC
# Charge 60%, Discharge 80%, set SoC 95%
./set_soc.sh --charge-limit 60 --discharge-limit 80 95

# Dry-run (no writes): preview StorCtl and limits
./set_soc.sh --dry-run --storctl block_charge --charge-limit 50 80

# Wake battery from standby, then set SoC to 80%
./set_soc.sh --wake 80

# Wake only (restore original if no SoC given)
./set_soc.sh --wake

# Use Storage Model base address (float-layout example 40313)
./set_soc.sh --storage-base 40313 80
```

No GRID reference (do not touch ChaGriSet):

```bash
# Status without reading/printing ChaGriSet
GRID_FLAG_ADDR="" ./set_soc.sh --status

# Night profile: block charging hard, allow discharge, set Reserve-SoC to 20%
GRID_FLAG_ADDR="" ./set_soc.sh --storctl block_charge --charge-limit 0 --discharge-limit 100 20

# Day profile: allow charging from PV again (UI must have grid-charging disabled)
GRID_FLAG_ADDR="" ./set_soc.sh --storctl allow_all --charge-limit 100 --discharge-limit 100
```

Advanced options:

```bash
# Help
./set_soc.sh --help

# Verify on a different address/format (e.g., read back as int+SF)
./set_soc.sh --verify-addr 40361 --verify-mode sf 95

# Alternative verify modes: u16 | float-be | float-swap | sf
# Tolerance (for float/sf):
./set_soc.sh --verify-addr 40361 --verify-mode sf --tolerance 1.0 95

# Force float writing (not needed for Reserve-SoC; Storage model uses int+SF)
# Big-endian float:
./set_soc.sh --float --verify-addr 40360 --verify-mode float-be 95
# Swapped 32-bit float (word-swapped):
./set_soc.sh --float --float-swap --verify-addr 40360 --verify-mode float-swap 95

Charge/discharge limits (InWRte/OutWRte):

These optional limits set the allowed charging/discharging rates as percentages, scaled using InOutWRte_SF from the Storage model.

```bash
# Only limit charge to 70%, keep discharge default 100%, set SoC to 90%
./set_soc.sh --charge-limit 70 90

# Set both
./set_soc.sh --charge-limit 60 --discharge-limit 50 80

# Override addresses if your map differs (defaults shown)
./set_soc.sh --inwrte-addr 40362 --outwrte-addr 40363 --inout-sf-addr 40365 85
```

Notes:

- Limits default to 100% (no restriction) when not provided.
- The script interprets InOutWRte_SF as signed (sunssf) and clamps implausible values to -2 to avoid proxy artifacts.
- When a proxy returns raw 65535 for a limit, status displays "N/A".
- If you set charge or discharge limit to 0% without specifying `--storctl`, the script auto-enables a matching StorCtl mode (e.g., `block_charge`).

Self-check (safe environment verification):

```bash
# Verify mbpoll/python3 presence and helper script without any writes
./set_soc.sh --self-check
```

Hard charge/discharge control (Storage Control window):

The script can optionally control the Storage Control window (StorCtl_Mod, model 124) to hard-block charge/discharge for a period.

```bash
# Block charging hard, and set Reserve-SoC to 80%
./set_soc.sh --storctl block_charge 80

# Other modes (values in parentheses):
# allow_all (100), block_discharge (101), block_charge (102), block_all (103)

# Custom address (default 40358)
./set_soc.sh --storctl block_all --storctl-addr 40358 90
```

Notes:

- Some firmware requires enabling “Wechselrichter-Steuerung über Modbus” and ensuring the Modbus control priority is high enough for StorCtl_Mod to take effect.
- `--storctl` is optional and independent of ChaGriSet; you can use both if desired.
- You can run `--dry-run` with any combination to preview actions without writing.

```

Environment variables:

- `MBPOLL_PORT` (default 5021) — proxy port
- `WR_IP` (default 192.168.42.201) — inverter IP for direct mode
- `WR_PORT` (default 502) — inverter Modbus port for direct mode
- `GRID_FLAG_ADDR` (default 40371) — ChaGriSet register address
- `STORCTL_ADDR` (default 40358) — StorCtl_Mod register address
- `INWRTE_ADDR` (default 40362) — InWRte (charge limit)
- `OUTWRTE_ADDR` (default 40363) — OutWRte (discharge limit)
- `INOUT_SF_ADDR` (default 40365) — InOutWRte_SF (scale factor for both limits)
- `REGISTER` (default 40361) — MinRsvPct (u16)
- `REGISTER_SF` (default 40375) — MinRsvPct_SF (sunssf)

Notes:

- Even if the inverter is set to “FLOAT” data format for inverter model registers, the Storage (124) model parameters stay int+SF. Use `--float` only for tests elsewhere.
- If reads via proxy return dummy values (65535 or -1), use `--direct` to target the inverter directly.
 - ChaGriSet values: 0=PV (charging from grid disabled), 1=GRID (charging from grid enabled).

## Useful tools in this folder

- `inspect_regs.py` — Read registers and interpret as u16/s16 and 32-bit pairs (u32/i32/float BE/swap). Parser is robust to mbpoll headers.
- `write_float.py` — Write IEEE754 float32 to two holding registers; supports `--order be|swap`.
- `sunspec_list_models.py` — Enumerate SunSpec model IDs and address ranges from 40001.
- `dump_sunspec_snapshot.py` — Dump all holding registers grouped by SunSpec models to CSV.
- `diff_sunspec_snapshots.py` — Diff two snapshots (reports changed u16 and interprets 32-bit pairs; also handles int+SF where possible).
- `find_soc_register.py` — Scan an address range for a target value under multiple interpretations (u16, fixed-point scales, int+SF, floats).

## Find a readable SoC or target register (procedure)

If you want to locate a register that reflects the current Reserve-SoC target or another SoC-related value:

1. Take a baseline snapshot (preferably direct to inverter):

```bash
python3 dump_sunspec_snapshot.py --host 192.168.42.201 --port 502 --slave 1 --out before.csv
```

1. Change the Reserve-SoC (e.g., 95%):

```bash
./set_soc.sh --direct 192.168.42.201:502 95
```

1. Take an after snapshot:

```bash
python3 dump_sunspec_snapshot.py --host 192.168.42.201 --port 502 --slave 1 --out after.csv
```

1. Diff the snapshots:

```bash
python3 diff_sunspec_snapshots.py --old before.csv --new after.csv
```

Tips:

- Look for changes around 40361 (value) and 40375 (scale). For int+SF interpretation of a changed register, use `--verify-addr <reg> --verify-mode sf` with `set_soc.sh` to confirm.
- Many input registers (30xxx) can return dummy values via some proxies; prefer direct reads.

## Troubleshooting

- mbpoll connection errors:
  - Ensure host/port are reachable; for proxy, check HomeAssistant/evcc setup
- Dummy or 65535 values:
  - Indicates non-implemented or proxy-limited reads. Try `--direct`.
- Float write fails (IllegalValue):
  - Storage setpoints aren’t floats. Use default int+SF path (no `--float`).

## License

This folder contains custom scripts for local control/diagnostics. Use at your own risk. Always verify on non-critical systems before using in production.
