#!/bin/bash
GEN24_IP="192.168.42.201"
SLAVE_ID=1
REGISTER=40358

# Einmalige Abfrage (-1) und nur die Zeile mit dem Registerwert herausfiltern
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

