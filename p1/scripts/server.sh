#!/bin/bash
set -euo pipefail

SERVER_IP="$1"
: "${K3S_TOKEN:?K3S_TOKEN is not set}"
export DEBIAN_FRONTEND=noninteractive

echo "[server] $(hostname) provisioning start (SERVER_IP=${SERVER_IP})"

# 필요한 패키지 먼저 설치 (k3s 설치가 멈춰도 ifconfig는 쓸 수 있게)
apt-get update -qq
apt-get install -y -qq curl net-tools

# Debian은 ifconfig가 /usr/sbin에 있어서 일반 유저 PATH에 추가 (중복 방지)
grep -q '/usr/sbin' /home/vagrant/.bashrc || \
  echo 'export PATH=$PATH:/usr/sbin:/sbin' >> /home/vagrant/.bashrc

IFACE=$(ip -o -4 addr show | awk -v ip="$SERVER_IP" '$4 ~ "^"ip"/" {print $2; exit}')
if [ -z "$IFACE" ]; then
  echo "[server] ERROR: ${SERVER_IP} 가 붙은 인터페이스를 못 찾음"
  ip -br a
  exit 1
fi
echo "[server] cluster interface: ${IFACE}"

# K3s server(controller) 설치, 미리 정한 token 사용
# p1에서 안 쓰는 기본 앱(traefik, metrics-server, servicelb)을 꺼서 메모리 절약
curl -sfL https://get.k3s.io | K3S_TOKEN="${K3S_TOKEN}" INSTALL_K3S_EXEC="server \
  --node-ip ${SERVER_IP} \
  --flannel-iface ${IFACE} \
  --write-kubeconfig-mode 644 \
  --disable traefik \
  --disable metrics-server \
  --disable servicelb" sh -

echo "[server] done"
