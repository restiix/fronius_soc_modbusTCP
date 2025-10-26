#!/bin/bash

# Fronius GEN24 Modbus-Mapping Checker nach Neustart
# Voraussetzung: mbpoll installiert

GEN24_IP="192.168.42.201"
SLAVE_ID=1
REGISTER=40360
TIMEOUT=60  # Sekunden bis zur Abbruchprüfung
VALUE_TO_SET=""  # Optional: z. B. 95

function check_mapping() {
  RAW=$(mbpoll -1 -m tcp $GEN24_IP -a $SLAVE_ID -t 4 -r $REGISTER -c 1 2>/dev/null \
        | awk -v reg="[$REGISTER]:" '$1==reg {print $2}' | xargs)
  echo "$RAW"
}

echo "⏳ Warte auf WR-Neustart und Modbus-Verfügbarkeit ..."

SECONDS=0
while [ $SECONDS -lt $TIMEOUT ]; do
  RAW=$(check_mapping)
  if [[ "$RAW" =~ ^[0-9]+$ ]] && [ "$RAW" -ne 65535 ]; then
    echo "✅ WR ist erreichbar – Mapping int+SF erkannt – aktueller Wert: $RAW %"
    if [ -n "$VALUE_TO_SET" ]; then
      echo "🛠️ Setze Reserve-SoC auf $VALUE_TO_SET % ..."
      mbpoll -1 -m tcp $GEN24_IP -a $SLAVE_ID -t 4 -r $REGISTER $VALUE_TO_SET >/dev/null
      sleep 1
      NEW=$(check_mapping)
      echo "✅ Neuer Wert: $NEW %"
    fi
    exit 0
  fi
  sleep 5
done

echo "❌ Timeout – WR nicht erreichbar oder Mapping noch falsch (float?)"
exit 1

