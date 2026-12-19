#!/bin/bash
set -euo pipefail

SERVER_IP="$1"
WORKER_IP="$2"
: "${K3S_TOKEN:?K3S_TOKEN is not set}"
export DEBIAN_FRONTEND=noninteractive

echo "[agent] $(hostname) provisioning start (SERVER_IP=${SERVER_IP}, WORKER_IP=${WORKER_IP})"

# 필요한 패키지 먼저 설치 (k3s 설치가 멈춰도 ifconfig는 쓸 수 있게)
apt-get update -qq
apt-get install -y -qq curl net-tools

# Debian은 ifconfig가 /usr/sbin에 있어서 일반 유저 PATH에 추가 (중복 방지)
grep -q '/usr/sbin' /home/vagrant/.bashrc || \
  echo 'export PATH=$PATH:/usr/sbin:/sbin' >> /home/vagrant/.bashrc

IFACE=$(ip -o -4 addr show | awk -v ip="$WORKER_IP" '$4 ~ "^"ip"/" {print $2; exit}')
if [ -z "$IFACE" ]; then
  echo "[agent] ERROR: ${WORKER_IP} 가 붙은 인터페이스를 못 찾음"
  ip -br a
  exit 1
fi
echo "[agent] cluster interface: ${IFACE}"

# server의 API(6443)가 응답할 때까지 대기 (최대 5분)
for i in $(seq 1 60); do
  code=$(curl -sk -o /dev/null -w '%{http_code}' "https://${SERVER_IP}:6443/" || true)
  [ "$code" != "000" ] && break
  echo "[agent] waiting for server API... (${i})"
  sleep 5
done

# K3s agent 설치: K3S_URL이 있으면 설치 스크립트가 agent 모드로 설치함
curl -sfL https://get.k3s.io | \
  K3S_URL="https://${SERVER_IP}:6443" \
  K3S_TOKEN="${K3S_TOKEN}" \
  INSTALL_K3S_EXEC="agent --node-ip ${WORKER_IP} --flannel-iface ${IFACE}" sh -

echo "[agent] done"
