#!/usr/bin/env bash
set -euo pipefail

FQDN="$(hostname -f)"
SHORT_NAME="$(hostname -s)"

# Individuazione dell'IP privato sulla subnet 192.168.60.0/24
PRIV_IP="$(ip -o -4 addr show | awk '$4 ~ /^192\.168\.60\./ {split($4, a, "/"); print a[1]; exit}')"

# Pulizia eventuali voci precedenti riferite a questo hostname in /etc/hosts
sed -i "/[[:space:]]${SHORT_NAME}\([[:space:]]\|$\)/d" /etc/hosts

# Registrazione statica di tutte le macchine del lab per risoluzione interna immediata
cat << 'EOF' > /etc/hosts
127.0.0.1   localhost localhost.localdomain localhost4 localhost4.localdomain4
::1         localhost localhost.localdomain localhost6 localhost6.localdomain6

192.168.60.10   ca-um0-ctl001.az-a.m0.carcano.home.arpa ca-um0-ctl001.az-a.m0 vagrant-station
192.168.60.11   ca-uc1-bld001.az-a.c1.carcano.home.arpa ca-uc1-bld001.az-a.c1 vagrant-runner01
192.168.60.21   ca-us1-wrk001.az-a.s1.carcano.home.arpa ca-us1-wrk001.az-a.s1 vagrant-node01
192.168.60.22   ca-us1-wrk002.az-b.s1.carcano.home.arpa ca-us1-wrk002.az-b.s1 vagrant-node02
EOF

echo "Configured /etc/hosts for ${FQDN} (${PRIV_IP:-no-private-ip})"
