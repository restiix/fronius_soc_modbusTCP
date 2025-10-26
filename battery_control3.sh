#!/bin/bash
GEN24_IP="192.168.42.201"
SLAVE_ID=1
REG_STORCTL=40358
REG_RESERVE=40360

function read_status() {
  VALUE=$(mbpoll -1 -m tcp $GEN24_IP -a $SLAVE_ID -t 4 -r $REG_STORCTL -c 1 2>/dev/null \
          | awk -v reg="[$REG_STORCTL]:" '$1==reg {print $2}' | xargs)

  case $VALUE in
    0|100) STATUS="Normalbetrieb (alles frei)" ;;
    1|101) STATUS="Entladung blockiert" ;;
    2|102) STATUS="Laden blockiert" ;;
    3|103) STATUS="Laden + Entladen blockiert (evtl. nicht unterstützt)" ;;
    *)     STATUS="Unbekannter Wert ($VALUE)" ;;
  esac

  echo "StorCtl_Mod ($REG_STORCTL): $VALUE → $STATUS"
}

function write_value() {
  local NEWVAL=$1
  if [ "$NEWVAL" -eq 3 ]; then
    echo "Setze block_all (Workaround: erst 1, dann 2)..."
    mbpoll -1 -m tcp $GEN24_IP -a $SLAVE_ID -t 4 -r $REG_STORCTL 1 >/dev/null
    sleep 1
    mbpoll -1 -m tcp $GEN24_IP -a $SLAVE_ID -t 4 -r $REG_STORCTL 2 >/dev/null
  else
    echo "Setze StorCtl_Mod ($REG_STORCTL) auf $NEWVAL ..."
    mbpoll -1 -m tcp $GEN24_IP -a $SLAVE_ID -t 4 -r $REG_STORCTL $NEWVAL >/dev/null
  fi
  sleep 1
  read_status
}

function set_reserve() {
  local RES=$1
  echo "Setze Reserve-SoC ($REG_RESERVE) auf $RES % ..."
  mbpoll -1 -m tcp $GEN24_IP -a $SLAVE_ID -t 4 -r $REG_RESERVE $RES >/dev/null
  sleep 1
  CUR=$(mbpoll -1 -m tcp $GEN24_IP -a $SLAVE_ID -t 4 -r $REG_RESERVE -c 1 2>/dev/null \
        | awk -v reg="[$REG_RESERVE]:" '$1==reg {print $2}' | xargs)
  echo "Aktueller Reserve-SoC: $CUR %"
}

case "$1" in
  status|"")
    read_status
    ;;
  block_discharge|1)
    write_value 1
    ;;
  block_charge|2)
    write_value 2
    ;;
  block_all|3)
    write_value 3
    ;;
  allow_all|0)
    write_value 0
    ;;
  reserve)
    if [ -z "$2" ]; then
      echo "Bitte Wert angeben, z.B.: $0 reserve 100"
    else
      set_reserve $2
    fi
    ;;
  *)
    echo "Usage: $0 [status|allow_all|block_discharge|block_charge|block_all| |0|1|2|3|reserve <Wert>]"
    ;;
esac

