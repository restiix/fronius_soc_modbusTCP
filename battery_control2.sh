#!/bin/bash
GEN24_IP="192.168.42.201"
SLAVE_ID=1
REGISTER=40358

function read_status() {
  VALUE=$(mbpoll -1 -m tcp $GEN24_IP -a $SLAVE_ID -t 4 -r $REGISTER -c 1 2>/dev/null \
          | awk -v reg="[$REGISTER]:" '$1==reg {print $2}' | xargs)

  case $VALUE in
    0|100) STATUS="Normalbetrieb" ;;
    1|101) STATUS="Entladung blockiert" ;;
    2|102) STATUS="Laden blockiert" ;;
    3|103) STATUS="Laden + Entladen blockiert (evtl. nicht unterstützt)" ;;
    *)     STATUS="Unbekannter Wert ($VALUE)" ;;
  esac

  echo "StorCtl_Mod ($REGISTER): $VALUE → $STATUS"
}

function write_value() {
  local NEWVAL=$1
  if [ "$NEWVAL" -eq 3 ]; then
    echo "Setze block_all (Workaround: erst 1, dann 2)..."
    mbpoll -1 -m tcp $GEN24_IP -a $SLAVE_ID -t 4 -r $REGISTER 1 >/dev/null
    sleep 1
    mbpoll -1 -m tcp $GEN24_IP -a $SLAVE_ID -t 4 -r $REGISTER 2 >/dev/null
  else
    echo "Setze StorCtl_Mod ($REGISTER) auf $NEWVAL ..."
    mbpoll -1 -m tcp $GEN24_IP -a $SLAVE_ID -t 4 -r $REGISTER $NEWVAL >/dev/null
  fi
  sleep 1
  read_status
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
  *)
    echo "Usage: $0 [status|allow_all|block_discharge|block_charge|block_all| |0|1|2|3]"
    ;;
esac

