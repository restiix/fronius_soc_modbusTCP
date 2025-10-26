#!/bin/bash
GEN24_IP="192.168.42.201"
SLAVE_ID=1
REGISTER=40358

function read_status() {
  VALUE=$(mbpoll -1 -m tcp $GEN24_IP -a $SLAVE_ID -t 4 -r $REGISTER -c 1 2>/dev/null \
          | awk -v reg="[$REGISTER]:" '$1==reg {print $2}')

  case $VALUE in
    100) STATUS="Normalbetrieb" ;;
    101) STATUS="Entladung blockiert" ;;
    102) STATUS="Laden blockiert" ;;
    103) STATUS="Laden + Entladen blockiert" ;;
    *)   STATUS="Unbekannter Wert ($VALUE)" ;;
  esac

  echo "StorCtl_Mod ($REGISTER): $VALUE → $STATUS"
}

function write_value() {
  local NEWVAL=$1
  echo "Setze StorCtl_Mod ($REGISTER) auf $NEWVAL ..."
  mbpoll -1 -m tcp $GEN24_IP -a $SLAVE_ID -t 4 -r $REGISTER $NEWVAL
}

case "$1" in
  status)
    read_status
    ;;
  block_discharge)
    write_value 101
    ;;
  block_charge)
    write_value 102
    ;;
  block_all)
    write_value 103
    ;;
  allow_all)
    write_value 100
    ;;
  *)
    echo "Usage: $0 [status|block_discharge|block_charge|block_all|allow_all]"
    ;;
esac

