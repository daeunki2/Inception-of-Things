cat > create-iot-kvm.sh <<'EOF'
#!/bin/bash
# 학교 PC에서 실행: KVM(유저 모드)으로 iot-kvm을 만들고 Debian 13을 자동 설치
# 같은 폴더에 preseed.cfg, setup-iot-host.sh 가 있어야 함
set -euo pipefail

NAME=iot-kvm
DIR=/home/suna/sgoinfre/goinfre/Perso/suna/Inceptionofthings2     # 디스크를 둘 곳 (sgoinfre)
DISK="$DIR/$NAME.qcow2"
LOCATION=https://deb.debian.org/debian/dists/trixie/main/installer-amd64/
HERE="$(cd "$(dirname "$0")" && pwd)"

[ "$(cat /sys/module/kvm_intel/parameters/nested)" = "Y" ] || { echo "nested 가상화가 꺼져 있음"; exit 1; }
if virsh -c qemu:///session dominfo "$NAME" >/dev/null 2>&1; then
  echo "$NAME 이 이미 있음. 지우려면: virsh -c qemu:///session undefine $NAME && rm -f $DISK"; exit 1
fi
mkdir -p "$DIR"

read -rsp "suna 유저 비밀번호: " PW; echo
HASH=$(openssl passwd -6 "$PW"); unset PW

TMP=$(mktemp -d); trap 'rm -rf "$TMP"' EXIT
sed "s|__PASSWORD_HASH__|$HASH|" "$HERE/preseed.cfg" > "$TMP/preseed.cfg"
cp "$HERE/setup-iot-host.sh" "$TMP/setup-iot-host.sh"

virt-install --connect qemu:///session \
  --name "$NAME" \
  --memory 8192 --vcpus 4 \
  --cpu host-passthrough \
  --disk path="$DISK",size=40,format=qcow2 \
  --location "$LOCATION" \
  --initrd-inject "$TMP/preseed.cfg" \
  --initrd-inject "$TMP/setup-iot-host.sh" \
  --extra-args "auto=true priority=critical locale=en_US.UTF-8 keymap=us hostname=iot-kvm domain= preseed/file=/preseed.cfg" \
  --osinfo debian13 \
  --network user \
  --graphics spice --video virtio \
  --security type=none \
  --noautoconsole --wait -1

echo "설치 완료. 화면 열기: virt-viewer -c qemu:///session $NAME"
EOF
