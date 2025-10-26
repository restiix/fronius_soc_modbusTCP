#!/bin/bash

# Fronius GEN24 Reserve-SoC Setter mit Mapping-Erkennung
# Voraussetzung: mbpoll installiert

GEN24_IP="homeassistant"
SLAVE_ID=1
REGISTER=40360

function usage() {
  echo "Usage: $0 <Wert in %>   # z.B. $0 95"
  exit 1
}

if [ -z "$1" ]; then
  usage
fi

VALUE=$1

echo "🔍 Prüfe aktuellen Mapping-Modus anhand Register $REGISTER ..."
RAW=$(mbpoll -1 -m tcp $GEN24_IP -a $SLAVE_ID -t 4 -r $REGISTER -p 5021 -c 1 2>/dev/null \
      | awk -v reg="[$REGISTER]:" '$1==reg {print $2}' | xargs)

if [ "$RAW" == "65535" ]; then
  echo "⚠️ Aktuelles Mapping ist FLOAT – Register $REGISTER liefert Dummywert."
  echo "❌ Reserve-SoC kann nicht gesetzt werden. Bitte im Webinterface auf int+SF umstellen und WR neu starten."
  exit 1
fi

echo "✅ Mapping scheint korrekt (int+SF) – aktueller Wert: $RAW %"
echo "🛠️ Setze Reserve-SoC auf $VALUE % ..."
mbpoll -1 -m tcp $GEN24_IP -a $SLAVE_ID -t 4 -r $REGISTER $VALUE >/dev/null
sleep 1

NEW=$(mbpoll -1 -m tcp $GEN24_IP -a $SLAVE_ID -t 4 -r $REGISTER -c 1 2>/dev/null \
      | awk -v reg="[$REGISTER]:" '$1==reg {print $2}' | xargs)

if [ "$NEW" == "$VALUE" ]; then
  echo "✅ Reserve-SoC erfolgreich gesetzt: $NEW %"
else
  echo "⚠️ Rücklesewert abweichend: $NEW % – bitte manuell prüfen"
fi

