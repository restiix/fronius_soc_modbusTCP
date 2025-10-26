
#!/bin/bash

# Fronius GEN24 Reserve-SoC Setter mit Mapping-Erkennung
# Voraussetzung: mbpoll installiert

GEN24_IP="homeassistant"
SLAVE_ID=1
# Resolve this script's directory for relative helper calls
SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" >/dev/null 2>&1 && pwd)"
# Default to Storage model (124): MinRsvPct at 40361 with SF at 40375
REGISTER=40361
REGISTER_SF=40375
# Allow overriding mbpoll port via env var; default kept from original script (proxy)
MBPOLL_PORT=${MBPOLL_PORT:-5021}
# Direct WR connection defaults
WR_IP=${WR_IP:-192.168.42.201}
WR_PORT=${WR_PORT:-502}

# Flags
DEBUG=0
DIRECT=0
FLOAT=0
FLOAT_SWAP=0
VERIFY_ADDR=""
VERIFY_MODE=""
TOLERANCE="0.5"
VERIFY_ABS=0
VERIFY_SF=""
STATUS_ONLY=0
STORCTL_MODE=""
STORCTL_ADDR=${STORCTL_ADDR:-40358}
PRESET=""
DRY_RUN=0
SELF_CHECK=0
 
# Rate limits (percent). Defaults are 100% if not provided.
CHARGE_LIMIT=${CHARGE_LIMIT:-100}
DISCHARGE_LIMIT=${DISCHARGE_LIMIT:-100}
INWRTE_ADDR=${INWRTE_ADDR:-40362}
OUTWRTE_ADDR=${OUTWRTE_ADDR:-40363}
INOUT_SF_ADDR=${INOUT_SF_ADDR:-40365}
WAKE=0

# Optional: Base address of Basic Storage Controls (Model 124)
# Typical: int+SF base 40303; float base 40313
STORAGE_BASE="${STORAGE_BASE:-}"
OFFSET_STORCTL=55      # 40358-40303
OFFSET_MINRSVPCT=58    # 40361-40303
OFFSET_INWRTE=59       # 40362-40303
OFFSET_OUTWRTE=60      # 40363-40303
OFFSET_INOUT_SF=62     # 40365-40303
OFFSET_CHAGRISET=68    # 40371-40303
OFFSET_MINRSV_SF=72    # 40375-40303

# Ladequellen-Policy (Standard: nur PV-Überschuss)
# Fronius: ChaGriSet (Modell 124) erlaubt/verboten Laden aus dem GRID. Dieses Flag ist logisch UND
# mit dem UI-Häkchen "Batterieladung aus EVU Netz erlauben" verknüpft. Um via Flag zu steuern,
# muss das UI-Häkchen aktiv sein.
# Steuerung per Flag-Register (anpassbar, Default entspricht ChaGriSet): PV=0, GRID=1
LOAD_MODE="PV"
GRID_FLAG_ADDR=${GRID_FLAG_ADDR:-40371}
GRID_FLAG_PV_VAL=${GRID_FLAG_PV_VAL:-0}
GRID_FLAG=${GRID_FLAG:-1}

# Show usage helper early so it exists when parsing --help
function usage() {
  echo "Usage: $0 [--float [--float-swap]] [--direct [IP:PORT]] [--load PV|GRID|--grid-allow|--grid-block] [--charge-limit <pct>] [--discharge-limit <pct>] [--storctl allow_all|block_charge|block_discharge|block_all] [--wake] [--preset pv-only|pv-only-hard|grid-allowed|block-all] [--storage-base <addr>] [--verify-addr <addr>] [--verify-mode u16|float-be|float-swap|sf] [--tolerance <f>] [<Wert in %>]"
  echo "Beispiele:"
  echo "  $0 95"
  echo "  $0 --direct 192.168.42.201:502 95"
  echo "  $0 --direct --float --verify-addr 40360 --verify-mode float-be 95"
  echo "  $0 --float --float-swap --verify-addr 40362 --verify-mode sf --tolerance 1.0 95"
  echo "  $0 --load GRID 95                 # erlaubt Nachladen aus dem GRID (Standard: nur PV)"
  echo "  $0 --storctl block_charge 80      # blockiert Laden hart via StorCtl_Mod, setzt Reserve-SoC=80%"
  echo "  $0 --storctl block_discharge      # nur StorCtl_Mod setzen (kein SoC-Wert nötig)"
  echo "  $0 --grid-allow 80                # Kurzform für --load GRID"
  echo "  $0 --grid-block 80                # Kurzform für --load PV"
  echo "  $0 --charge-limit 60 --discharge-limit 80 95  # Begrenze Laden/Entladen (InWRte/OutWRte) und setze 95%"
  echo "  $0 --wake 80                      # Batterie aus Standby wecken (kurz 0% schreiben), dann auf 80% setzen"
  echo "  $0 --storage-base 40313 80        # Basisadresse (float-Layout); Adressen werden aus Offsets berechnet"
  echo "  $0 --dry-run --storctl block_charge 80  # Trockenlauf: zeigt, was geschrieben würde, ohne zu schreiben"
  echo -e "Ladequellen-Flag (ChaGriSet) – UND mit UI 'Batterieladung aus EVU Netz erlauben':"
  echo "  --grid-flag-addr <addr>          # Default 40371 (ChaGriSet)"
  echo "  --cha-griset-addr <addr>         # Alias für obige Option"
  echo "  --flag-pv <val>             # Default 0 (PV-only)"
  echo "  --flag-grid <val>           # Default 1 (GRID erlaubt)"
  echo -e "Storage Control Fenster (hartes Erzwingen; optional):"
  echo "  --storctl <mode>                 # allow_all | block_charge | block_discharge | block_all"
  echo "  --storctl-addr <addr>            # Default 40358 (StorCtl_Mod)"
  echo -e "Presets (kombinieren ChaGriSet + StorCtl_Mod):"
  echo "  --preset pv-only                 # ChaGriSet=PV (0), StorCtl unverändert"
  echo "  --preset pv-only-hard            # ChaGriSet=PV (0), StorCtl block_charge (102)"
  echo "  --preset grid-allowed            # ChaGriSet=GRID (1), StorCtl allow_all (100)"
  echo "  --preset block-all               # ChaGriSet=PV (0), StorCtl block_all (103)"
  echo -e "Charge/Discharge Limits (optional, Standard 100%):"
  echo "  --charge-limit <pct>             # InWRte (Prozent, skaliert via InOutWRte_SF)"
  echo "  --discharge-limit <pct>          # OutWRte (Prozent, skaliert via InOutWRte_SF)"
  echo "  --inwrte-addr <addr>             # Default 40362 (InWRte)"
  echo "  --outwrte-addr <addr>            # Default 40363 (OutWRte)"
  echo "  --inout-sf-addr <addr>           # Default 40365 (InOutWRte_SF)"
  echo -e "Batterie wecken (Standby → aktiv):"
  echo "  --wake                           # schreibt kurz MinRsvPct=0%, danach Sollwert/Original"
  echo -e "Modell 124 Basisadresse (für float vs. int+SF Layout):"
  echo "  --storage-base <addr>            # z. B. 40303 (int+SF) oder 40313 (float); berechnet Zieladressen per Offset"
  echo "\nAllgemein:"
  echo "  --dry-run                        # keine Schreibzugriffe, nur Ankündigungen (sicherer Test)"
  echo "  --self-check                     # prüft Abhängigkeiten und Helferskripte, keine Geräteänderungen"
  exit 1
}

# Parse simple flags: --debug, --direct [IP:PORT], --wr-ip <ip>, --wr-port <port>
while [ "${1:-}" != "" ] && [[ "$1" =~ ^- ]]; do
  case "$1" in
    --debug)
      DEBUG=1; shift ;;
    --direct)
      DIRECT=1;
      # Optional Argument: IP:PORT direkt nach --direct
      if [ -n "${2:-}" ] && [[ "$2" != -* ]] && [[ "$2" == *:* ]]; then
        WR_IP="${2%%:*}"; WR_PORT="${2##*:}"; shift 2
      else
        shift
      fi
      ;;
    --float)
      FLOAT=1; shift ;;
    --float-swap)
      FLOAT_SWAP=1; shift ;;
    --register)
      REGISTER="$2"; shift 2 ;;
    --sf-register)
      REGISTER_SF="$2"; shift 2 ;;
    --wr-ip)
      WR_IP="$2"; shift 2 ;;
    --wr-port)
      WR_PORT="$2"; shift 2 ;;
    --slave)
      SLAVE_ID="$2"; shift 2 ;;
    --verify-addr)
      VERIFY_ADDR="$2"; shift 2 ;;
    --verify-mode)
      VERIFY_MODE="$2"; shift 2 ;;
    --verify-abs)
      VERIFY_ABS=1; shift ;;
    --verify-sf)
      VERIFY_SF="$2"; shift 2 ;;
    --tolerance)
      TOLERANCE="$2"; shift 2 ;;
    --charge-limit)
      CHARGE_LIMIT="$2"; shift 2 ;;
    --discharge-limit)
      DISCHARGE_LIMIT="$2"; shift 2 ;;
    --load)
      case "$2" in
        PV|pv|Pv) LOAD_MODE="PV" ;;
        GRID|grid|Grid) LOAD_MODE="GRID" ;;
        *) echo "⚠️ Unbekannter --load Wert '$2' (erlaubt: PV|GRID) – verwende Default PV" ;;
      esac
      shift 2 ;;
    --grid-flag-addr)
      GRID_FLAG_ADDR="$2"; shift 2 ;;
    --cha-griset-addr)
      GRID_FLAG_ADDR="$2"; shift 2 ;;
    --flag-pv)
      GRID_FLAG_PV_VAL="$2"; shift 2 ;;
    --flag-grid)
      GRID_FLAG="$2"; shift 2 ;;
    --grid-allow)
      LOAD_MODE="GRID"; shift ;;
    --grid-block)
      LOAD_MODE="PV"; shift ;;
    --storctl)
      STORCTL_MODE="$2"; shift 2 ;;
    --storctl-addr)
      STORCTL_ADDR="$2"; shift 2 ;;
    --wake)
      WAKE=1; shift ;;
    --inwrte-addr)
      INWRTE_ADDR="$2"; shift 2 ;;
    --outwrte-addr)
      OUTWRTE_ADDR="$2"; shift 2 ;;
    --inout-sf-addr)
      INOUT_SF_ADDR="$2"; shift 2 ;;
    --storage-base)
      STORAGE_BASE="$2"; shift 2 ;;
    --preset)
      PRESET="$2"; shift 2 ;;
    --help)
      usage ;;
    --status)
      STATUS_ONLY=1; shift ;;
    --dry-run)
      DRY_RUN=1; shift ;;
    --self-check)
      SELF_CHECK=1; shift ;;
    *)
      break ;;
  esac
done

set -o pipefail

function die() {
  echo "ERROR: $*" >&2
  exit 1
}

# Self-check: prüfen von Tools und Helferskripten; keine Writes
if [ "$SELF_CHECK" -eq 1 ]; then
  echo "🔎 Self-check: prüfe Umgebung …"
  # Prüfe mbpoll
  if command -v mbpoll >/dev/null 2>&1; then
    echo "  ✔ mbpoll gefunden: $(command -v mbpoll)"
  else
    echo "  ✘ mbpoll nicht gefunden (bitte installieren)"; exit 2
  fi
  # Prüfe python3
  if command -v python3 >/dev/null 2>&1; then
    echo "  ✔ python3 gefunden: $(command -v python3)"
  else
    echo "  ✘ python3 nicht gefunden (bitte installieren)"; exit 2
  fi
  # Prüfe Helferskript
  if [ -f "$SCRIPT_DIR/write_float.py" ]; then
    echo "  ✔ Helfer vorhanden: write_float.py (im Skriptverzeichnis)"
  else
    echo "  ✘ Helfer fehlt: $SCRIPT_DIR/write_float.py"; exit 2
  fi
  # Probe-Lesen eines kleinen Bereichs ohne Schreiben (proxy, falls erreichbar)
  echo "  ⏳ Lese Testregister (proxy) …"
  mbpoll -1 -m tcp "$GEN24_IP" -a "$SLAVE_ID" -t 4 -r 40001 -c 2 -p "$MBPOLL_PORT" >/dev/null 2>&1 && \
    echo "  ✔ Lesetest (proxy) ok" || echo "  ⚠️ Lesetest (proxy) fehlgeschlagen (optional)"
  # Direkt (falls WR_IP erreichbar)
  echo "  ⏳ Lese Testregister (direct) …"
  mbpoll -1 -m tcp "$WR_IP" -a "$SLAVE_ID" -t 4 -r 40001 -c 2 -p "$WR_PORT" >/dev/null 2>&1 && \
    echo "  ✔ Lesetest (direct) ok" || echo "  ⚠️ Lesetest (direct) fehlgeschlagen (optional)"
  echo "✅ Self-check abgeschlossen"
  exit 0
fi

# If a storage base is provided, recompute addresses by offsets (Model 124)
if [ -n "$STORAGE_BASE" ]; then
  # Normalize to integer
  base=$(printf '%d' "$STORAGE_BASE" 2>/dev/null || echo "")
  if [ -n "$base" ]; then
    STORCTL_ADDR=$((base + OFFSET_STORCTL))
    REGISTER=$((base + OFFSET_MINRSVPCT))
    INWRTE_ADDR=$((base + OFFSET_INWRTE))
    OUTWRTE_ADDR=$((base + OFFSET_OUTWRTE))
    INOUT_SF_ADDR=$((base + OFFSET_INOUT_SF))
    # Nur setzen, wenn GRID_FLAG_ADDR nicht explizit leer gelassen wurde
    if [ -n "$GRID_FLAG_ADDR" ]; then
      GRID_FLAG_ADDR=$((base + OFFSET_CHAGRISET))
    fi
    REGISTER_SF=$((base + OFFSET_MINRSV_SF))
    if [ "$DEBUG" -eq 1 ]; then
      echo "ℹ️ Storage-Base=$base → STORCTL=$STORCTL_ADDR, MinRsv=$REGISTER(SF @$REGISTER_SF), In=$INWRTE_ADDR, Out=$OUTWRTE_ADDR, SF=$INOUT_SF_ADDR, ChaGriSet=$GRID_FLAG_ADDR" >&2
    fi
  else
    echo "⚠️ Ungültige --storage-base: '$STORAGE_BASE'" >&2
  fi
fi

DO_SOC=0
if [ $STATUS_ONLY -eq 0 ]; then
  if [ -n "$1" ]; then
    VALUE=$1
    DO_SOC=1
  fi
fi

if [ $STATUS_ONLY -eq 0 ] && [ $DO_SOC -eq 1 ]; then
  # Validate integer and range 0-100
  if ! [[ "$VALUE" =~ ^[0-9]+$ ]]; then
    die "Wert muss eine ganze Zahl sein (0-100)."
  fi
  if [ "$VALUE" -lt 0 ] || [ "$VALUE" -gt 100 ]; then
    die "Wert außerhalb des erlaubten Bereichs 0-100."
  fi
fi

echo "🔍 Lese Prüfreferenz Register $REGISTER zur Einordnung (Dummywerte werden ignoriert) ..."

# Ladequellen-Policy vor dem Schreiben anwenden
apply_grid_policy() {
  local mode="$1"   # PV|GRID
  local host="$GEN24_IP" port="$MBPOLL_PORT"
  if [ "${DIRECT:-0}" -eq 1 ]; then host="$WR_IP"; port="$WR_PORT"; fi
  if [ -z "$GRID_FLAG_ADDR" ]; then
    return 0
  fi
  local target_val
  if [ "$mode" = "GRID" ]; then target_val="$GRID_FLAG"; else target_val="$GRID_FLAG_PV_VAL"; fi
  echo "🔧 Ladequelle ($mode): schreibe ChaGriSet @$GRID_FLAG_ADDR = $target_val"
  if [ "$DRY_RUN" -eq 1 ]; then
    echo "   (DRY-RUN) würde schreiben: @$GRID_FLAG_ADDR = $target_val"
  else
    mbpoll -1 -m tcp $host -a $SLAVE_ID -t 4 -r $GRID_FLAG_ADDR $target_val -p $port >/dev/null 2>&1 || true
  fi
  RB=$(mbpoll -1 -m tcp $host -a $SLAVE_ID -t 4 -r $GRID_FLAG_ADDR -c 1 -p $port 2>/dev/null | awk -v rr="[$GRID_FLAG_ADDR]:" '$1==rr {print $2}' | xargs)
  if [ -n "$RB" ]; then echo "   → gelesen @$GRID_FLAG_ADDR (ChaGriSet): $RB"; fi
}

# Apply InWRte/OutWRte limits using InOutWRte_SF
apply_rate_limits() {
  local host="$GEN24_IP" port="$MBPOLL_PORT"
  if [ "${DIRECT:-0}" -eq 1 ]; then host="$WR_IP"; port="$WR_PORT"; fi
  # Read SF (signed) with fallback
  local SF_RAW SF
  SF_RAW=$(mbpoll -1 -m tcp $host -a $SLAVE_ID -t 4 -r $INOUT_SF_ADDR -c 1 -p $port 2>/dev/null | awk -v rr="[$INOUT_SF_ADDR]:" '$1==rr {print $2}' | xargs)
  if [ -z "$SF_RAW" ] && [ "${DIRECT:-0}" -eq 0 ]; then
    SF_RAW=$(mbpoll -1 -m tcp $WR_IP -a $SLAVE_ID -t 4 -r $INOUT_SF_ADDR -c 1 -p $WR_PORT 2>/dev/null | awk -v rr="[$INOUT_SF_ADDR]:" '$1==rr {print $2}' | xargs)
  fi
  SF=$SF_RAW
  if [ -z "$SF" ]; then SF=-2; fi
  if [ "$SF" -ge 32768 ] 2>/dev/null; then SF=$((SF-65536)); fi
  # Clamp unrealistic SF from proxies to a sane default
  if [ "$SF" -gt 3 ] || [ "$SF" -lt -10 ]; then
    echo "⚠️ Unplausibler InOutWRte_SF ($SF) – verwende SF=-2" >&2
    SF=-2
  fi
  # Compute raws and write
  for pair in "in,$INWRTE_ADDR,$CHARGE_LIMIT" "out,$OUTWRTE_ADDR,$DISCHARGE_LIMIT"; do
    IFS=',' read -r kind addr pct <<<"$pair"
    raw=$(python3 - "$pct" "$SF" <<'PY'
import sys
val=float(sys.argv[1]); sf=int(sys.argv[2])
raw=round(val/(10**sf))
print(int(raw))
PY
)
    echo "🔧 Limit ($kind): $pct% (SF=$SF → raw=$raw) -> @$addr"
    if [ "$DRY_RUN" -eq 1 ]; then
      echo "   (DRY-RUN) würde schreiben: @$addr = $raw"
    else
      mbpoll -1 -m tcp $host -a $SLAVE_ID -t 4 -r $addr $raw -p $port >/dev/null 2>&1 || true
    fi
  done
}

# Optional: Storage Control Fenster setzen (Modell 124: StorCtl_Mod @40358)
apply_storctl() {
  [ -z "$STORCTL_MODE" ] && return 0
  local host="$GEN24_IP" port="$MBPOLL_PORT"
  if [ "${DIRECT:-0}" -eq 1 ]; then host="$WR_IP"; port="$WR_PORT"; fi
  local newval
  case "$STORCTL_MODE" in
    allow_all) newval=100 ;;
    block_discharge) newval=101 ;;
    block_charge) newval=102 ;;
    block_all) newval=103 ;;
    *) echo "⚠️ Unbekannter --storctl Modus '$STORCTL_MODE' (erlaubt: allow_all|block_charge|block_discharge|block_all)"; return 0 ;;
  esac
  echo "🔒 StorCtl_Mod @$STORCTL_ADDR: setze $STORCTL_MODE ($newval)"
  if [ "$DRY_RUN" -eq 1 ]; then
    echo "   (DRY-RUN) würde schreiben: @$STORCTL_ADDR = $newval"
  else
    mbpoll -1 -m tcp $host -a $SLAVE_ID -t 4 -r $STORCTL_ADDR $newval -p $port >/dev/null 2>&1 || true
  fi
  RB=$(mbpoll -1 -m tcp $host -a $SLAVE_ID -t 4 -r $STORCTL_ADDR -c 1 -p $port 2>/dev/null | awk -v rr="[$STORCTL_ADDR]:" '$1==rr {print $2}' | xargs)
  [ -n "$RB" ] && echo "   → gelesen @$STORCTL_ADDR: $RB"
}

function read_register_raw() {
  local host="$1"; local port="$2"; local out
  out=$(mbpoll -1 -m tcp $host -a $SLAVE_ID -t 4 -r $REGISTER -p $port -c 1 2>&1 || true)
  echo "$out"
}

# Try proxy read first unless DIRECT was requested
if [ "${DIRECT:-0}" -eq 1 ]; then
  RAW_OUTPUT=$(read_register_raw "$WR_IP" "$WR_PORT")
else
  RAW_OUTPUT=$(read_register_raw "$GEN24_IP" "$MBPOLL_PORT")
fi
if [ "${DEBUG:-0}" -eq 1 ]; then
  echo "--- RAW mbpoll output (read) ---" >&2
  echo "$RAW_OUTPUT" >&2
  echo "--- end raw output ---" >&2
fi

RAW=$(echo "$RAW_OUTPUT" | awk -v reg="[$REGISTER]:" '$1==reg {print $2}' | xargs || true)

# Fallback: falls die genaue Spaltenmatch fehlschlägt, nimm erste Zahl aus Ausgabe
if [ -z "${RAW}" ]; then
  # fallback: try direct WR if proxy read failed and DIRECT not forced off
  if [ "${DIRECT:-0}" -eq 0 ]; then
    echo "ℹ️ Proxy-Lesen lieferte nichts brauchbares — versuche direktes Lesen vom Wechselrichter $WR_IP:$WR_PORT ..."
    RAW_OUTPUT=$(read_register_raw "$WR_IP" "$WR_PORT")
    if [ "${DEBUG:-0}" -eq 1 ]; then
      echo "--- RAW mbpoll output (read direct) ---" >&2
      echo "$RAW_OUTPUT" >&2
      echo "--- end raw output ---" >&2
    fi
    RAW=$(echo "$RAW_OUTPUT" | awk -v reg="[$REGISTER]:" '$1==reg {print $2}' | xargs || true)
  fi
fi

if [ -z "${RAW}" ]; then
  die "Konnte aktuellen Wert nicht auslesen. Prüfe Erreichbarkeit ($GEN24_IP und $WR_IP) und mbpoll-Ausgabe."
fi

if [ "${RAW}" = "65535" ]; then
  if [ "${FLOAT:-0}" -eq 1 ]; then
    echo "⚠️ Register $REGISTER liefert Dummywert – schreibe dennoch Float wie angefordert."
  else
    echo "ℹ️ Prüfreferenz liefert Dummywert. Falls FLOAT aktiv ist, verwende bitte --float."
  fi
else
    if [ "${FLOAT:-0}" -eq 1 ]; then
    echo "ℹ️ Prüfreferenzwert: $RAW (FLOAT-Modus gefordert)"
  else
    echo "ℹ️ Aktueller (u16) Prüfreferenzwert: $RAW"
  fi
fi

if [ $STATUS_ONLY -eq 1 ]; then
  echo "ℹ️ Statusabfrage (keine Änderungen):"
  host=$GEN24_IP; port=$MBPOLL_PORT; [ "${DIRECT:-0}" -eq 1 ] && { host=$WR_IP; port=$WR_PORT; }
  # ChaGriSet Status nur anzeigen, wenn GRID_FLAG_ADDR gesetzt ist
  if [ -n "$GRID_FLAG_ADDR" ]; then
    ADDR=$GRID_FLAG_ADDR
    RB=$(mbpoll -1 -m tcp $host -a $SLAVE_ID -t 4 -r $ADDR -c 1 -p $port 2>/dev/null | awk -v rr="[$ADDR]:" '$1==rr {print $2}' | xargs)
    [ -n "$RB" ] && echo "  ChaGriSet @$ADDR: $RB"
  fi
  # StorCtl_Mod Status
  SRB=$(mbpoll -1 -m tcp $host -a $SLAVE_ID -t 4 -r $STORCTL_ADDR -c 1 -p $port 2>/dev/null | awk -v rr="[$STORCTL_ADDR]:" '$1==rr {print $2}' | xargs)
  [ -n "$SRB" ] && echo "  StorCtl_Mod @$STORCTL_ADDR: $SRB"
  # Limits InWRte/OutWRte + SF
  INVAL=$(mbpoll -1 -m tcp $host -a $SLAVE_ID -t 4 -r $INWRTE_ADDR -c 1 -p $port 2>/dev/null | awk -v rr="[$INWRTE_ADDR]:" '$1==rr {print $2}' | xargs)
  OUTVAL=$(mbpoll -1 -m tcp $host -a $SLAVE_ID -t 4 -r $OUTWRTE_ADDR -c 1 -p $port 2>/dev/null | awk -v rr="[$OUTWRTE_ADDR]:" '$1==rr {print $2}' | xargs)
  SFR=$(mbpoll -1 -m tcp $host -a $SLAVE_ID -t 4 -r $INOUT_SF_ADDR -c 1 -p $port 2>/dev/null | awk -v rr="[$INOUT_SF_ADDR]:" '$1==rr {print $2}' | xargs)
  if [ -n "$INVAL" ] && [ -n "$OUTVAL" ] && [ -n "$SFR" ]; then
  LIMSTR=$(python3 - "$INVAL" "$OUTVAL" "$SFR" <<'PY'
import sys
iv=int(sys.argv[1]) if sys.argv[1] else 0
ov=int(sys.argv[2]) if sys.argv[2] else 0
sf_raw=int(sys.argv[3]) if sys.argv[3] else -2
if sf_raw>=32768:
  sf_raw-=65536
# clamp to sane range [-10,3]; typical is -2
sf = sf_raw
if sf>3 or sf<-10:
  sf = -2
scale = 10**sf
def fmt(v):
  return "N/A" if v==65535 else f"{v*scale:.1f}"
print(f"InWRte={fmt(iv)} %, OutWRte={fmt(ov)} %, SF={sf}")
PY
)
    echo "  Limits: $LIMSTR"
  fi
  # Reserve-SoC int+SF
  V=$(mbpoll -1 -m tcp $host -a $SLAVE_ID -t 4 -r $REGISTER -c 1 -p $port 2>/dev/null | awk -v rr="[$REGISTER]:" '$1==rr {print $2}' | xargs)
  SFV=$(mbpoll -1 -m tcp $host -a $SLAVE_ID -t 4 -r $REGISTER_SF -c 1 -p $port 2>/dev/null | awk -v rr="[$REGISTER_SF]:" '$1==rr {print $2}' | xargs)
  if [ -n "$V" ] && [ -n "$SFV" ]; then
    SOC=$(python3 - "$V" "$SFV" <<'PY'
import sys
v=int(sys.argv[1]); sf=int(sys.argv[2])
if sf>=32768: sf-=65536
print(v*(10**sf))
PY
)
    echo "  MinRsvPct @${REGISTER} with SF @${REGISTER_SF}: $SOC %"
  else
    echo "  MinRsvPct gelesen: v='${V:-}', sf='${SFV:-}'"
  fi
  exit 0
fi

apply_grid_policy "$LOAD_MODE"

# Apply preset if requested (overrides individual picks sensibly)
if [ -n "$PRESET" ]; then
  case "$PRESET" in
    pv-only)
      LOAD_MODE="PV"; STORCTL_MODE="" ;;
    pv-only-hard)
      LOAD_MODE="PV"; STORCTL_MODE="block_charge" ;;
    grid-allowed)
      LOAD_MODE="GRID"; STORCTL_MODE="allow_all" ;;
    block-all)
      LOAD_MODE="PV"; STORCTL_MODE="block_all" ;;
    *) echo "⚠️ Unbekanntes --preset '$PRESET' (pv-only|pv-only-hard|grid-allowed|block-all)" ;;
  esac
  # Re-apply grid policy after preset normalization
  apply_grid_policy "$LOAD_MODE"
fi

# Auto-enforce StorCtl when 0% limits are requested (only if --storctl not given)
if [ -z "$STORCTL_MODE" ]; then
  if [ "${CHARGE_LIMIT:-}" = "0" ] && [ "${DISCHARGE_LIMIT:-}" = "0" ]; then
    STORCTL_MODE="block_all"; echo "ℹ️ Auto-StorCtl: beide Limits 0% → block_all"
  elif [ "${CHARGE_LIMIT:-}" = "0" ]; then
    STORCTL_MODE="block_charge"; echo "ℹ️ Auto-StorCtl: charge-limit 0% → block_charge"
  elif [ "${DISCHARGE_LIMIT:-}" = "0" ]; then
    STORCTL_MODE="block_discharge"; echo "ℹ️ Auto-StorCtl: discharge-limit 0% → block_discharge"
  fi
fi

apply_storctl
apply_rate_limits

# Optional: Wake battery by briefly setting MinRsvPct to 0%, then restore/apply target
if [ "$WAKE" -eq 1 ]; then
  host=$GEN24_IP; port=$MBPOLL_PORT; [ "${DIRECT:-0}" -eq 1 ] && { host=$WR_IP; port=$WR_PORT; }
  echo "🔔 Wake: setze MinRsvPct vorübergehend auf 0% (Batterie wecken)"
  # Originalwert sichern (roh + SF)
  ORIG_RAW=$(mbpoll -1 -m tcp $host -a $SLAVE_ID -t 4 -r $REGISTER -c 1 -p $port 2>/dev/null | awk -v rr="[$REGISTER]:" '$1==rr {print $2}' | xargs)
  ORIG_SF=$(mbpoll -1 -m tcp $host -a $SLAVE_ID -t 4 -r $REGISTER_SF -c 1 -p $port 2>/dev/null | awk -v rr="[$REGISTER_SF]:" '$1==rr {print $2}' | xargs)
  if [ "$DRY_RUN" -eq 1 ]; then
    echo "   (DRY-RUN) würde schreiben: @$REGISTER = 0"
  else
    # write raw 0 (independent of SF)
    if ! mbpoll -1 -m tcp $host -a $SLAVE_ID -t 4 -r $REGISTER 0 -p $port >/dev/null 2>&1; then
      # fallback to direct if proxy failed and not already direct
      if [ "${DIRECT:-0}" -eq 0 ]; then
        mbpoll -1 -m tcp $WR_IP -a $SLAVE_ID -t 4 -r $REGISTER 0 -p $WR_PORT >/dev/null 2>&1 || true
      fi
    fi
  fi
  sleep 2
  # Wenn kein Ziel-SoC übergeben wurde, originalen Rohwert zurückschreiben
  if [ $DO_SOC -eq 0 ]; then
    if [ "$DRY_RUN" -eq 1 ]; then
      echo "   (DRY-RUN) würde Originalwert wiederherstellen: @$REGISTER = ${ORIG_RAW:-<unbekannt>}"
    else
      if [ -n "$ORIG_RAW" ]; then
        if ! mbpoll -1 -m tcp $host -a $SLAVE_ID -t 4 -r $REGISTER "$ORIG_RAW" -p $port >/dev/null 2>&1; then
          if [ "${DIRECT:-0}" -eq 0 ]; then
            mbpoll -1 -m tcp $WR_IP -a $SLAVE_ID -t 4 -r $REGISTER "$ORIG_RAW" -p $WR_PORT >/dev/null 2>&1 || true
          fi
        fi
        echo "   → Originalwert wiederhergestellt"
      else
        echo "   ⚠️ Originalwert konnte nicht ermittelt werden; kein Restore durchgeführt"
      fi
    fi
  fi
fi

if [ $DO_SOC -eq 1 ]; then
echo "🛠️ Setze Reserve-SoC auf $VALUE % ..."
  function write_register() {
    local host="$1"; local port="$2"; local val="$3"
    if [ "$DRY_RUN" -eq 1 ]; then
      echo "   (DRY-RUN) würde schreiben: @$REGISTER = $val"
      return 0
    fi
    mbpoll -1 -m tcp $host -a $SLAVE_ID -t 4 -r $REGISTER $val -p $port >/dev/null 2>&1
    return $?
  }

  # Try writing first to same host we read from; if that fails and we used proxy, fallback to direct
  if [ "${FLOAT:-0}" -eq 1 ]; then
    # call python helper to write float
    if [ "${DIRECT:-0}" -eq 1 ]; then
      ORDER_ARG=$( [ "${FLOAT_SWAP:-0}" -eq 1 ] && echo "--order swap" || echo "--order be" )
      if [ "$DRY_RUN" -eq 1 ]; then
        echo "   (DRY-RUN) würde Float schreiben (@$REGISTER = $VALUE, $ORDER_ARG)"
      else
        python3 "$SCRIPT_DIR/write_float.py" "$WR_IP" "$WR_PORT" $SLAVE_ID $REGISTER $VALUE $ORDER_ARG || die "Float write failed"
      fi
    else
      # try proxy first, then direct
      ORDER_ARG=$( [ "${FLOAT_SWAP:-0}" -eq 1 ] && echo "--order swap" || echo "--order be" )
      if [ "$DRY_RUN" -eq 1 ]; then
        echo "   (DRY-RUN) würde Float schreiben (@$REGISTER = $VALUE, $ORDER_ARG)"
      else
        python3 "$SCRIPT_DIR/write_float.py" "$GEN24_IP" "$MBPOLL_PORT" $SLAVE_ID $REGISTER $VALUE $ORDER_ARG >/dev/null 2>&1 || \
          python3 "$SCRIPT_DIR/write_float.py" "$WR_IP" "$WR_PORT" $SLAVE_ID $REGISTER $VALUE $ORDER_ARG || die "Float write failed"
      fi
    fi
  else
    # int+SF Pfad: Skalenfaktor lesen und Rohwert berechnen
    function read_any_reg() {
      local host="$1"; local port="$2"; local reg="$3"
      mbpoll -1 -m tcp $host -a $SLAVE_ID -t 4 -r $reg -c 1 -p $port 2>/dev/null | awk -v rr="[$reg]:" '$1==rr {print $2}'
    }
    # Hole SF, versuche Proxy dann direkt (wenn nicht im Direktmodus)
    local_host=$WR_IP; local_port=$WR_PORT
  if [ "${DIRECT:-0}" -eq 0 ]; then local_host=$GEN24_IP; local_port=$MBPOLL_PORT; fi
    SF_RAW=$(read_any_reg "$local_host" "$local_port" "$REGISTER_SF")
    if [ -z "$SF_RAW" ] && [ "${DIRECT:-0}" -eq 0 ]; then
      SF_RAW=$(read_any_reg "$WR_IP" "$WR_PORT" "$REGISTER_SF")
    fi
    if [ -z "$SF_RAW" ]; then
      echo "⚠️ Konnte SF aus Register $REGISTER_SF nicht lesen – nehme Default SF=-2 an."
      SF=-2
    else
      # als signed 16 interpretieren
      SF=$SF_RAW
  if [ "${SF:-0}" -ge 32768 ]; then SF=$((SF-65536)); fi
    fi
    # Rohwert: raw = VALUE / (10**SF)
    RAWVAL=$(python3 - "$VALUE" "$SF" <<'PY'
import sys
val=float(sys.argv[1]); sf=int(sys.argv[2])
raw=round(val/(10**sf))
print(int(raw))
PY
)
    echo "ℹ️ Verwende SF=$SF → Rohwert=$RAWVAL"
    # Schreiben
    if [ "${DIRECT:-0}" -eq 1 ]; then
      if ! write_register "$WR_IP" "$WR_PORT" "$RAWVAL"; then
        die "Fehler beim Schreiben des Registers direkt zum WR. Keine Änderungen durchgeführt."
      fi
    else
      if ! write_register "$GEN24_IP" "$MBPOLL_PORT" "$RAWVAL"; then
        echo "⚠️ Schreiben über Proxy fehlgeschlagen, versuche direktes Schreiben..."
        if ! write_register "$WR_IP" "$WR_PORT" "$RAWVAL"; then
          die "Fehler beim Schreiben des Registers direkt zum WR. Keine Änderungen durchgeführt."
        fi
      fi
    fi
    # Default-Verifikation, wenn keine explizite Verify-Adresse gesetzt ist: lies eigenes Register + SF
    if [ -z "$VERIFY_ADDR" ] && [ -z "$VERIFY_MODE" ]; then
      VERIFY_ADDR="$REGISTER"; VERIFY_MODE="sf"; VERIFY_SF="$REGISTER_SF"
    fi
  fi
sleep 1



# Optional: Verifikation über alternative Adresse/Interpretation
function read_u16() {
  local addr="$1"; local host="$2"; local port="$3"
  mbpoll -1 -m tcp $host -a $SLAVE_ID -t 4 -r $addr -c 1 -p $port 2>/dev/null | awk -v reg="[$addr]:" '$1==reg {print $2}'
}
function read_pair() {
  local addr="$1"; local host="$2"; local port="$3"
  mbpoll -1 -m tcp $host -a $SLAVE_ID -t 4 -r $addr -c 2 -p $port 2>/dev/null | awk -v a1="[$addr]:" -v a2="[$((addr+1))]:" '$1==a1 {v1=$2} $1==a2 {v2=$2} END{print v1, v2}'
}
function be_float_from_pair() {
  # inputs: high low
  python3 - "$1" "$2" <<'PY'
import sys, struct
hi=int(sys.argv[1])&0xFFFF
lo=int(sys.argv[2])&0xFFFF
b=struct.pack('>HH',hi,lo)
print(struct.unpack('>f',b)[0])
PY
}
function sw_float_from_pair() {
  python3 - "$1" "$2" <<'PY'
import sys, struct
hi=int(sys.argv[1])&0xFFFF
lo=int(sys.argv[2])&0xFFFF
b=struct.pack('>HH',lo,hi)
print(struct.unpack('>f',b)[0])
PY
}

if [ -n "$VERIFY_ADDR" ] && [ -n "$VERIFY_MODE" ]; then
  local_host=$WR_IP; local_port=$WR_PORT
  if [ "${DIRECT:-0}" -eq 0 ]; then local_host=$GEN24_IP; local_port=$MBPOLL_PORT; fi
  case "$VERIFY_MODE" in
    u16)
      RB=$(read_u16 "$VERIFY_ADDR" "$local_host" "$local_port" | xargs)
      if [ -n "$RB" ] && [ "$RB" -eq "$VALUE" ] 2>/dev/null; then
        echo "✅ Verifiziert (u16 @$VERIFY_ADDR): $RB %"
      else
        echo "⚠️ Verifikation fehlgeschlagen (u16 @$VERIFY_ADDR): gelesen='${RB:-<leer>}'"
      fi
      ;;
    float-be|float-swap)
      read -r H L <<<"$(read_pair "$VERIFY_ADDR" "$local_host" "$local_port")"
      if [ -n "$H" ] && [ -n "$L" ]; then
        if [ "$VERIFY_MODE" = "float-be" ]; then
          F=$(be_float_from_pair "$H" "$L")
        else
          F=$(sw_float_from_pair "$H" "$L")
        fi
        # Vergleich mit Toleranz
        DIFF=$(python3 - "$F" "$VALUE" "$VERIFY_ABS" <<'PY'
import sys
val=float(sys.argv[1]); target=float(sys.argv[2]); use_abs=int(sys.argv[3])
if use_abs:
    val=abs(val)
print(abs(val-target))
PY
)
        awk -v d="$DIFF" -v t="$TOLERANCE" 'BEGIN{exit !(d<=t)}'
        if [ $? -eq 0 ]; then
          if [ "${VERIFY_ABS:-0}" -eq 1 ]; then
            echo "✅ Verifiziert ($VERIFY_MODE @$VERIFY_ADDR, abs): $F ≈ $VALUE (±$TOLERANCE)"
          else
            echo "✅ Verifiziert ($VERIFY_MODE @$VERIFY_ADDR): $F ≈ $VALUE (±$TOLERANCE)"
          fi
        else
          if [ "${VERIFY_ABS:-0}" -eq 1 ]; then
            echo "⚠️ Verifikation abweichend ($VERIFY_MODE @$VERIFY_ADDR, abs): $F (Soll $VALUE, Tol $TOLERANCE)"
          else
            echo "⚠️ Verifikation abweichend ($VERIFY_MODE @$VERIFY_ADDR): $F (Soll $VALUE, Tol $TOLERANCE)"
          fi
        fi
      else
        echo "⚠️ Verifikation fehlgeschlagen ($VERIFY_MODE @$VERIFY_ADDR): Paar leer"
      fi
      ;;
    sf)
      # Lese Wert und separaten SF (nicht notwendigerweise auf +1)
      sf_addr="$VERIFY_SF"
      if [ -z "$sf_addr" ]; then sf_addr="$REGISTER_SF"; fi
      V=$(read_u16 "$VERIFY_ADDR" "$local_host" "$local_port" | xargs)
      SFV=$(read_u16 "$sf_addr" "$local_host" "$local_port" | xargs)
      if [ -n "$V" ] && [ -n "$SFV" ]; then
        SCALE=$(python3 - "$SFV" <<'PY'
import sys, math
sf=int(sys.argv[1]);
if sf>32767: sf-=65536
print(10**sf)
PY
)
        RB=$(python3 - "$V" "$SCALE" <<'PY'
import sys
v=int(sys.argv[1]); s=float(sys.argv[2])
print(v*s)
PY
)
        DIFF=$(python3 - "$RB" "$VALUE" <<'PY'
import sys
a=float(sys.argv[1]); b=float(sys.argv[2])
print(abs(a-b))
PY
)
        awk -v d="$DIFF" -v t="$TOLERANCE" 'BEGIN{exit !(d<=t)}'
        if [ $? -eq 0 ]; then
          echo "✅ Verifiziert (int+SF @$VERIFY_ADDR, SF@${sf_addr}): $RB ≈ $VALUE (±$TOLERANCE)"
        else
          echo "⚠️ Verifikation abweichend (int+SF @$VERIFY_ADDR, SF@${sf_addr}): $RB (Soll $VALUE, Tol $TOLERANCE)"
        fi
      else
        echo "⚠️ Verifikation fehlgeschlagen (int+SF @$VERIFY_ADDR, SF@${sf_addr}): Daten leer"
      fi
      ;;
    *)
      echo "⚠️ Unbekannter --verify-mode: $VERIFY_MODE"
      ;;
  esac
else
  echo "ℹ️ Keine Verifikation konfiguriert (--verify-addr/--verify-mode)"
fi

else
  echo "ℹ️ Kein SoC-Wert übergeben – angewendet: Grid-Policy, StorCtl_Mod und Limits."
fi

