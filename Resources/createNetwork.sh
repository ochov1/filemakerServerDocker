#!/usr/bin/env bash
set -u
set -o pipefail

## This script creates a MACVLAN network with the parameters passed.

HOST_IP=${1:-}           # IP address that will be assigned to the container host
GATEWAY=${2:-}           # ip address of the gateway in use by the network of the host
INTERFACE=${3:-}         # interface of the network in use by the host - find using ip r
NETWORKNAME=${4:-}
CIDR_PREFIX=${5:-24}     # optional: CIDR prefix length for the macvlan network

if [[ -z "${HOST_IP}" || -z "${GATEWAY}" || -z "${INTERFACE}" || -z "${NETWORKNAME}" ]]; then
    echo "Usage: $0 <host-ip> <gateway> <interface> <network-name> [cidr-prefix]" >&2
    exit 1
fi

# Build the network CIDR from the host IP and prefix.
# Docker expects the network address, not the host address, so we mask the host IP.
IFS=. read -r o1 o2 o3 o4 <<< "${HOST_IP}"
if [[ -z ${o4} ]]; then
    echo "Invalid host IP: ${HOST_IP}" >&2
    exit 1
fi

if ! [[ ${CIDR_PREFIX} =~ ^[0-9]+$ ]]; then
    echo "CIDR prefix must be numeric" >&2
    exit 1
fi

if (( CIDR_PREFIX < 0 || CIDR_PREFIX > 32 )); then
    echo "Invalid CIDR prefix: ${CIDR_PREFIX}" >&2
    exit 1
fi

ip_int=$(( (o1 << 24) + (o2 << 16) + (o3 << 8) + o4 ))
mask=$(( CIDR_PREFIX == 0 ? 0 : (0xFFFFFFFF << (32 - CIDR_PREFIX)) & 0xFFFFFFFF ))
network_int=$(( ip_int & mask ))
network_o1=$(( (network_int >> 24) & 0xFF ))
network_o2=$(( (network_int >> 16) & 0xFF ))
network_o3=$(( (network_int >> 8) & 0xFF ))
network_o4=$(( network_int & 0xFF ))
NETWORK_CIDR="${network_o1}.${network_o2}.${network_o3}.${network_o4}/${CIDR_PREFIX}"

# Checks for existing networks and removes containers that are connected
# Network is purged because there may be conflicting IP addresses in use.

OUTCOME=$(sudo docker network ls | grep $NETWORKNAME >/dev/null && echo 1 || echo 0)
if [ $OUTCOME -eq 1 ] ; then
    echo "   - Removing network with the name $NETWORKNAME"
    OUTCOME=$(docker network inspect $NETWORKNAME | grep Name | tail -n +2 | cut -d':' -f2 | tr -d ',"')
    VALUE=$(echo $OUTCOME | cut -d' ' -f 1)
    while [ -n "$OUTCOME" ];
    do
        docker container stop $VALUE > /dev/null
        echo "   - Removing $(docker container rm $VALUE)"
        OUTCOME=$(docker network inspect $NETWORKNAME | grep Name | tail -n +2 | cut -d':' -f2 | tr -d ',"')
        VALUE=$(echo $OUTCOME | cut -d' ' -f 1)
    done
    docker network rm $NETWORKNAME > /dev/null
fi

echo "   - Creating MACVLAN Network named $NETWORKNAME"

echo "      Parameters:"
echo "      - Gateway: $GATEWAY"
echo "      - Host IP: $HOST_IP"
echo "      - Network CIDR: $NETWORK_CIDR"
echo "      - Interface: $INTERFACE"

docker network create -d macvlan --subnet=$NETWORK_CIDR --gateway=$GATEWAY -o parent=$INTERFACE $NETWORKNAME
#echo "   - Network ID: $(docker network create -d macvlan --subnet=$NETWORK_CIDR --gateway=$GATEWAY -o parent=$INTERFACE --aux-address \'host=$HOST_IP\' $NETWORKNAME)"
sleep 5

# links network with system
ip link add $NETWORKNAME link $INTERFACE type macvlan mode bridge > /dev/null
ip link set $NETWORKNAME up > /dev/null

if ! command -v ifconfig &> /dev/null; then
	echo "ifconfig is not installed."
	echo " - installling net-tools"
	apt-get install net-tools -y > /dev/null
fi

# enable promiscuous mode on macvlan network adaptor. 
# this is needed if you run VM on apple silicon arm machine, since we are using static ip on the docker containers
ifconfig $NETWORKNAME promisc
