#!/bin/bash

set -euo pipefail

NAME="iot-kvm"
DIR="$(cd "$(dirname "$0")" && pwd -P)"
DISK="$DIR/$NAME.qcow2"
LOCATION="https://deb.debian.org/debian/dists/trixie/main/installer-amd64/"

echo "=== [1/5] Checking environment ==="

if [ ! -e /dev/kvm ]; then
    echo "KVM is unavailable."
    exit 1
fi

if [ "$(cat /sys/module/kvm_intel/parameters/nested)" != "Y" ]; then
    echo "Nested virtualization is disabled."
    exit 1
fi

for cmd in virsh virt-install openssl; do
    command -v "$cmd" >/dev/null || {
        echo "Missing command: $cmd"
        exit 1
    }
done

for file in preseed.cfg setup-iot-host.sh; do
    if [ ! -s "$DIR/$file" ]; then
        echo "Missing or empty file: $file"
        exit 1
    fi
done

if virsh -c qemu:///session dominfo "$NAME" >/dev/null 2>&1; then
    echo "Virtual machine already exists: $NAME"
    exit 1
fi

if [ -e "$DISK" ]; then
    echo "Disk already exists: $DISK"
    exit 1
fi

echo "=== [2/5] Creating user credentials ==="

read -rsp "VM password for daeunki2: " PW
echo

if [ -z "$PW" ]; then
    echo "Password cannot be empty."
    exit 1
fi

HASH=$(printf '%s\n' "$PW" | openssl passwd -6 -stdin)
unset PW

echo "=== [3/5] Preparing installation files ==="

TMP=$(mktemp -d)
trap 'rm -rf "$TMP"' EXIT

sed "s|__PASSWORD_HASH__|$HASH|" \
    "$DIR/preseed.cfg" > "$TMP/preseed.cfg"

unset HASH

cp "$DIR/setup-iot-host.sh" "$TMP/setup-iot-host.sh"

echo "=== [4/5] Creating Debian 13 virtual machine ==="

virt-install \
    --connect qemu:///session \
    --name "$NAME" \
    --memory 10240 \
    --vcpus 8 \
    --cpu host-passthrough \
    --virt-type kvm \
    --disk path="$DISK",size=80,format=qcow2,bus=virtio,sparse=yes \
    --location "$LOCATION" \
    --initrd-inject "$TMP/preseed.cfg" \
    --initrd-inject "$TMP/setup-iot-host.sh" \
    --extra-args "auto=true priority=critical locale=en_US.UTF-8 keymap=us hostname=iot-kvm domain= preseed/file=/preseed.cfg" \
    --osinfo debian13 \
    --network user \
    --graphics spice \
    --video virtio \
    --security type=none \
    --noautoconsole \
    --wait -1

echo "=== [5/5] Installation command completed ==="

echo "Open the virtual machine with:"
echo "virt-viewer -c qemu:///session $NAME"
