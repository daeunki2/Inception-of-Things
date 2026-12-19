cat > setup-iot-host.sh <<'EOF'
#!/bin/bash
# iot-kvm(Debian 13) 안에서 Vagrant + libvirt(KVM) 환경을 한 번에 세팅
# 실행: 일반 유저(suna)로  bash setup-iot-host.sh   (sudo로 실행하지 말 것)
set -euo pipefail

if [ "$(id -u)" -eq 0 ]; then
  echo "root가 아니라 일반 유저로 실행하세요 (vagrant 플러그인은 유저 홈에 설치됨)"; exit 1
fi

echo "== [1/6] nested 가상화 확인"
if [ "$(grep -c vmx /proc/cpuinfo)" -eq 0 ] || [ ! -e /dev/kvm ]; then
  echo "VT-x(vmx) 또는 /dev/kvm 이 없음 → 학교 PC의 virt-install --cpu host-passthrough 확인"; exit 1
fi

echo "== [2/6] apt 저장소 정리 + 패키지 설치"
sudo sed -i '/^deb cdrom:/s/^/#/' /etc/apt/sources.list
sudo apt-get update
sudo DEBIAN_FRONTEND=noninteractive apt-get upgrade -y
sudo DEBIAN_FRONTEND=noninteractive apt-get install -y \
  spice-vdagent curl gpg git \
  qemu-system-x86 libvirt-daemon-system libvirt-dev dnsmasq-base \
  pkg-config gcc make

echo "== [3/6] libvirt, kvm 그룹에 추가"
sudo usermod -aG libvirt,kvm "$USER"

echo "== [4/6] Vagrant 설치 (HashiCorp 공식 저장소)"
if [ ! -f /usr/share/keyrings/hashicorp.gpg ]; then
  curl -fsSL https://apt.releases.hashicorp.com/gpg | sudo gpg --dearmor -o /usr/share/keyrings/hashicorp.gpg
fi
echo "deb [signed-by=/usr/share/keyrings/hashicorp.gpg] https://apt.releases.hashicorp.com trixie main" \
  | sudo tee /etc/apt/sources.list.d/hashicorp.list >/dev/null
sudo apt-get update
sudo DEBIAN_FRONTEND=noninteractive apt-get install -y vagrant

echo "== [5/6] vagrant-libvirt 플러그인 설치"
vagrant plugin install vagrant-libvirt

echo "== [6/6] 환경변수 (.bashrc)"
grep -q VAGRANT_DEFAULT_PROVIDER ~/.bashrc || echo 'export VAGRANT_DEFAULT_PROVIDER=libvirt' >> ~/.bashrc
grep -q VAGRANT_NO_PARALLEL ~/.bashrc      || echo 'export VAGRANT_NO_PARALLEL=yes' >> ~/.bashrc

echo
echo "완료:"
vagrant --version
vagrant plugin list
echo
echo ">>> 로그아웃 후 다시 로그인하세요 (libvirt/kvm 그룹 + 클립보드 공유 적용)"
EOF
