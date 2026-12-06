#!/bin/sh
###########################################################################
# USTAWIENIA / SETTINGS - zmień na swoje, reszta skryptu ich używa
# change these to your own, the rest of the script uses them
###########################################################################

# Z-Wave JS Server - klucze przykładowe, zmień na swoje
# sample keys, change them to your own
S2_ACCESS_CONTROL_KEY="7764841BC794A54442E324682A550CEF"
S2_AUTHENTICATED_KEY="66EA86F088FFD6D7497E0B32BC0C8B99"
S2_UNAUTHENTICATED_KEY="2FAB1A27E19AE9C7CC6D18ACEB90C357"
S0_LEGACY_KEY="17DFB0C1BED4CABFF54E4B5375E257B3"

# Klucze USB - każdy ma inny ID! Sprawdź swoje poleceniem:  ls -l /dev/serial/by-id/
# USB dongles - every device has a different ID! Check yours with:  ls -l /dev/serial/by-id/
ZWAVE_DONGLE_ID="usb-0658_0200-if00"
ZIGBEE_DONGLE_ID="usb-ITead_Sonoff_Zigbee_3.0_USB_Dongle_Plus_XXXXXXXXXXXXXXXXXX-if00-port0"
DECONZ_DONGLE_ID="usb-dresden_elektronik_ingenieurtechnik_GmbH_ConBee_II_DE2123062-if00"

# Który stos Zigbee uruchomić / which Zigbee stack to run:
#   z2m    = Zigbee2MQTT + Mosquitto (np. Sonoff Zigbee 3.0 USB Dongle Plus)
#   deconz = deCONZ (ConBee II)
ZIGBEE_STACK="z2m"
# Typ adaptera dla Zigbee2MQTT / adapter type for Zigbee2MQTT:
#   zstack = Sonoff Dongle-P (CC2652P), CC2531, CC1352P
#   ember  = Sonoff Dongle-E (EFR32MG21), SkyConnect
#   deconz = ConBee/RaspBee,  zigate = ZiGate,  zboss = nRF52840
ZIGBEE_ADAPTER="zstack"
# Koordynator Zigbee po sieci (LAN/PoE, np. SMLIGHT SLZB-06 / SLZB-06Mg24):
#   puste "" = klucz USB wg ZIGBEE_DONGLE_ID ; albo adres TCP, np. "tcp://192.168.30.50:6638" (wtedy ZIGBEE_DONGLE_ID jest ignorowane)
# Network Zigbee coordinator (LAN/PoE): empty "" = USB dongle from ZIGBEE_DONGLE_ID, or a TCP address like "tcp://192.168.30.50:6638"
ZIGBEE_PORT=""
# Broker MQTT dla Zigbee2MQTT / MQTT broker for Zigbee2MQTT:
#   puste ""  = skrypt uruchomi własny Mosquitto na tym hoście (mqtt://localhost:1883)
#   empty ""  = the script starts its own Mosquitto on this host (mqtt://localhost:1883)
#   albo podaj istniejący / or point to an existing one, e.g. "mqtt://192.168.30.133:1884"
MQTT_SERVER=""
MQTT_USER=""        # opcjonalnie / optional
MQTT_PASSWORD=""    # opcjonalnie / optional

TZ="Europe/Warsaw"
NETWORK="ha-on-wyse"   #to jest nazwa mojej sieci - this is my network name
IPS="192.17.0"  #to jest prefix sieci, this is my network prefix

#
docker network create --subnet=$IPS.0/16 $NETWORK

################### change if You know, what to do!
# zmień, jeżeli wiesz, co robisz!

#create dirs
sudo mkdir -p /var/docker/home-assistant/data
sudo mkdir -p /var/docker/home-assistant/config/custom_components/nodered
sudo mkdir -p /var/docker/node-red/data
sudo mkdir -p /var/docker/deconz/config
sudo mkdir -p /var/docker/zwave-js-server/cache
sudo mkdir -p /var/docker/mosquitto/config /var/docker/mosquitto/data /var/docker/mosquitto/log
sudo mkdir -p /var/docker/z2m

#add permission
sudo chown -R root.docker /var/docker
sudo chmod -R ug+rw /var/docker
sudo chmod -R a+wrx /var/docker/node-red
#use of /dev/ttyACM0 etc
sudo usermod -a -G dialout $USER
sudo usermod -a -G dialout root

#remove old docker and instal a new one
#from https://docs.docker.com/engine/install/ubuntu/
sudo apt-get remove docker docker-engine docker.io containerd runc
sudo apt-get update
sudo apt-get install \
    ca-certificates \
    curl \
    gnupg \
    lsb-release -y -f
sudo mkdir -p /etc/apt/keyrings
sudo curl -fsSL https://download.docker.com/linux/ubuntu/gpg | sudo gpg --dearmor -o /etc/apt/keyrings/docker.gpg
sudo echo \
  "deb [arch=$(dpkg --print-architecture) signed-by=/etc/apt/keyrings/docker.gpg] https://download.docker.com/linux/ubuntu \
  $(lsb_release -cs) stable" | sudo tee /etc/apt/sources.list.d/docker.list > /dev/null
sudo apt-get update
sudo apt-get install docker-ce docker-ce-cli containerd.io docker-compose-plugin git -y -f


###########################################################################
# ZIGBEE
###########################################################################
if [ "$ZIGBEE_STACK" = "deconz" ]; then
#IP of my service: PREFIX.x -> 192.17.0.3
sudo docker run -d \
--name=deconz \
--restart=always \
--ip $IPS.3 \
--net $NETWORK \
-v /etc/localtime:/etc/localtime:ro \
-v /var/docker/deconz/config:/root/.local/share/dresden-elektronik/deCONZ \
--device=/dev/serial/by-id/$DECONZ_DONGLE_ID:/dev/ttyACM99 \
-e DECONZ_WEB_PORT=80 \
-e DECONZ_WS_PORT=443 \
-e DECONZ_VNC_PORT=5900 \
-e DECONZ_VNC_PASSWORD=test \
-e DECONZ_VNC_MODE=1 \
-e DECONZ_DEVICE=/dev/ttyACM99 \
-p 8124:80 \
-p 8125:443 \
-p 8126:5900 \
marthoc/deconz
####
# to edit service run: nano /lib/systemd/system/deconz.service
# and set Your own port like 8124 or above
fi

if [ "$ZIGBEE_STACK" = "z2m" ]; then
# Własny Mosquitto tylko gdy MQTT_SERVER puste / own Mosquitto only when MQTT_SERVER is empty
if [ -z "$MQTT_SERVER" ]; then
# Mosquitto (broker MQTT) - wymagany przez Zigbee2MQTT / required by Zigbee2MQTT
# --net=host (jak Home Assistant) ; port 1883 ; w Home Assistant dodaj integrację MQTT -> broker: localhost, port 1883
if [ ! -f /var/docker/mosquitto/config/mosquitto.conf ]; then
sudo tee /var/docker/mosquitto/config/mosquitto.conf > /dev/null <<EOF
listener 1883
allow_anonymous true
persistence true
persistence_location /mosquitto/data/
log_dest file /mosquitto/log/mosquitto.log
log_dest stdout
EOF
fi
sudo chown -R 1883:1883 /var/docker/mosquitto/data /var/docker/mosquitto/log
sudo docker run -d \
--name=mosquitto \
--restart=always \
--net=host \
-e TZ=$TZ \
-v /var/docker/mosquitto/config:/mosquitto/config \
-v /var/docker/mosquitto/data:/mosquitto/data \
-v /var/docker/mosquitto/log:/mosquitto/log \
eclipse-mosquitto
MQTT_SERVER="mqtt://localhost:1883"
fi

# Zigbee2MQTT 2.x - --net=host ; frontend: port 8080
# Od wersji 2.0 Z2M NIE wykrywa adaptera sam - wymaga serial.port i serial.adapter.
# Since 2.0 Z2M does NOT auto-discover the adapter - serial.port and serial.adapter are required.
# Konfiguracja startowa tworzona tylko gdy jej nie ma; port/adapter/mqtt dodatkowo
# wymuszane zmiennymi ZIGBEE2MQTT_CONFIG_* (działają też na starym configuration.yaml).
# USB albo TCP / USB or TCP
if [ -z "$ZIGBEE_PORT" ]; then
  Z2M_DEVICE="--device=/dev/serial/by-id/$ZIGBEE_DONGLE_ID:/dev/ttyACM0"
  ZIGBEE_PORT="/dev/ttyACM0"
else
  Z2M_DEVICE=""
fi
if [ ! -f /var/docker/z2m/configuration.yaml ]; then
sudo tee /var/docker/z2m/configuration.yaml > /dev/null <<EOF
version: 5
homeassistant:
  enabled: true
frontend:
  enabled: true
  port: 8080
mqtt:
  base_topic: zigbee2mqtt
  server: $MQTT_SERVER
serial:
  port: $ZIGBEE_PORT
  adapter: $ZIGBEE_ADAPTER
advanced:
  channel: 11
  network_key: GENERATE
  pan_id: GENERATE
  ext_pan_id: GENERATE
EOF
fi
sudo chown -R root.docker /var/docker/z2m
sudo chmod -R ug+rw /var/docker/z2m
sudo docker run -d \
--name=zigbee2mqtt \
--restart=always \
--net=host \
$Z2M_DEVICE \
-v /var/docker/z2m:/app/data \
-v /run/udev:/run/udev:ro \
-e TZ=$TZ \
-e ZIGBEE2MQTT_CONFIG_SERIAL_PORT=$ZIGBEE_PORT \
-e ZIGBEE2MQTT_CONFIG_SERIAL_ADAPTER=$ZIGBEE_ADAPTER \
-e ZIGBEE2MQTT_CONFIG_MQTT_SERVER=$MQTT_SERVER \
${MQTT_USER:+-e ZIGBEE2MQTT_CONFIG_MQTT_USER=$MQTT_USER} \
${MQTT_PASSWORD:+-e ZIGBEE2MQTT_CONFIG_MQTT_PASSWORD=$MQTT_PASSWORD} \
-e ZIGBEE2MQTT_CONFIG_FRONTEND_ENABLED=true \
-e ZIGBEE2MQTT_CONFIG_FRONTEND_PORT=8080 \
-e ZIGBEE2MQTT_CONFIG_HOMEASSISTANT_ENABLED=true \
koenkk/zigbee2mqtt
fi

###########################################################################
# Z-WAVE JS server
###########################################################################
# .env jest nadpisywany (nie dopisywany) - bezpieczne przy ponownym uruchomieniu skryptu
sudo tee /var/docker/zwave-js-server/.env > /dev/null <<EOF
S2_ACCESS_CONTROL_KEY=$S2_ACCESS_CONTROL_KEY
S2_AUTHENTICATED_KEY=$S2_AUTHENTICATED_KEY
S2_UNAUTHENTICATED_KEY=$S2_UNAUTHENTICATED_KEY
S0_LEGACY_KEY=$S0_LEGACY_KEY
EOF

sudo docker pull kpine/zwave-js-server:latest
sudo docker run -d --name=jsc --restart=always -p 3000:3000 -v "/var/docker/zwave-js-server/cache:/cache" --env-file=/var/docker/zwave-js-server/.env --device "/dev/serial/by-id/$ZWAVE_DONGLE_ID:/dev/zwave" kpine/zwave-js-server:latest

###########################################################################
# node-red
###########################################################################
sudo apt-get install g++ build-essential make -y
sudo update-alternatives --install /usr/bin/python python /usr/bin/python3 1
sudo docker run -d --name=nodered --restart=always \
-p 1880:1880 \
-e TZ=$TZ \
-v /etc/localtime:/etc/localtime:ro \
-v '/var/docker/node-red/data':'/data' \
nodered/node-red:latest

#creates plugin for NodeRed : node-red-contrib-home-assistant-websocket
#you have to add integeration (in Home Assistant) for NodeRed (url: http://[IP]:8123/config/integrations)
#and then link it in Node-Red, after You install node-red-contrib-home-assistant-websocket
sudo git clone https://github.com/zachowj/hass-node-red.git /var/docker/home-assistant/data/hass
sudo cp -R /var/docker/home-assistant/data/hass/custom_components /var/docker/home-assistant/config/custom_components/nodered

###########################################################################
# Home Assistant
###########################################################################
sudo docker run --restart always \
-d --name homeassistant \
-v /var/docker/home-assistant/config:/config \
-v /var/docker/home-assistant/data:/data \
-e TZ=$TZ \
--net=host \
ghcr.io/home-assistant/home-assistant:latest
