#!/bin/bash
# GEN24 Speicherstatus abfragen und interpretieren

GEN24_IP="192.168.42.201"
SLAVE_ID=1
REGISTER=40358

# Wert auslesen
# mbpoll -1 -m tcp 192.168.42.201 -a 1 -t 4 -r 40358 -c 1 | grep "\[40358\]:" | awk -F: '{print $2}'
VALUE=$(mbpoll -1 -m tcp $GEN24_IP -a $SLAVE_ID -t 4 -r $REGISTER -c 1 2> /dev/null | grep $REGISTER ) 
# | grep "\[$REGISTER\]" | awk -F: '{print $2}')

# Mapping
case $VALUE in
  100)
    STATUS="Normalbetrieb (alles frei)"
    ;;
  101)
    STATUS="Entladung blockiert"
    ;;
  102)
    STATUS="Laden blockiert"
    ;;
  103)
    STATUS="Laden + Entladen blockiert"
    ;;
  *)
    STATUS="Unbekannter Wert ($VALUE)"
    ;;
esac

echo "StorCtl_Mod ($REGISTER): $VALUE → $STATUS"

