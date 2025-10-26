#!/bin/bash
# IP deines GEN24
GEN24_IP="192.168.42.201"

echo "=== GEN24 Speicherstatus prüfen ==="

# 1. Modbus-Register 40358 (StorCtl_Mod) lesen
echo -n "StorCtl_Mod (40358): "
mbpoll -m tcp $GEN24_IP -a 1 -t 3 -r 358 -c 1 | grep '

\['

# 2. Powerflow-Daten per curl holen
echo "Aktueller Energiefluss:"
curl -s "http://$GEN24_IP/solar_api/v1/GetPowerFlowRealtimeData.fcgi" | jq '.Body.Data.Site.P_PV, .Body.Data.Site.P_Akku, .Body.Data.Site.P_Grid'

